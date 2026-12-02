"""Contrato de recepción sin acceso a bases ni servicios externos.

Desde api: python -m unittest discover -s tests -v
"""
import unittest
from unittest.mock import patch

from flask import Flask
from flask_jwt_extended import JWTManager, create_access_token
from flask_smorest import Api

from app.errors import NegocioError, registrar_manejadores
from app.routes import citas, examenes


class RecepcionTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = Flask(__name__)
        cls.app.config.update(TESTING=True, API_TITLE="Pruebas", API_VERSION="1",
                              OPENAPI_VERSION="3.0.3", JWT_SECRET_KEY="recepcion-test-secret-32-characters")
        JWTManager(cls.app)
        api = Api(cls.app)
        api.register_blueprint(citas.blp)
        api.register_blueprint(examenes.blp)
        registrar_manejadores(cls.app)
        with cls.app.app_context():
            cls.tokens = {rol: create_access_token(identity="1", additional_claims={
                "roles": [rol], "paciente_id": 10,
            }) for rol in ("LABORATORISTA", "MEDICO", "PACIENTE", "ADMIN")}

    def setUp(self):
        self.client = self.app.test_client()
        self.sp = self.enterContext(patch.object(examenes.azure, "sp"))
        self.uno = self.enterContext(patch.object(examenes.azure, "uno"))
        self.consulta = self.enterContext(patch.object(examenes.azure, "consulta", return_value=[]))
        self.detalle = self.enterContext(patch.object(examenes, "solicitud_detalle", return_value={
            "solicitud_id": 1, "paciente_id": 10, "estado": "PAGADA", "total": 25, "cita": None,
        }))

    def headers(self, rol="LABORATORISTA"):
        return {"Authorization": "Bearer " + self.tokens[rol]}

    def test_atendida_manual_rechazada_sin_tocar_bd(self):
        r = self.client.patch('/api/citas/1/estado', json={"estado": "ATENDIDA"}, headers=self.headers())
        self.assertEqual(r.status_code, 422)
        self.sp.assert_not_called()

    def test_llegada_requiere_version(self):
        r = self.client.patch('/api/citas/1/estado', json={"estado": "CONFIRMADA"}, headers=self.headers())
        self.assertEqual(r.status_code, 428)
        self.sp.assert_not_called()

    def test_llegada_no_consulta_pagos(self):
        self.uno.return_value = {"cita_id": 1, "paciente_id": 10, "estado": "CONFIRMADA"}
        r = self.client.patch('/api/citas/1/estado', json={"estado": "CONFIRMADA"},
                              headers={**self.headers(), "If-Match": '"0000000000000001"'})
        self.assertEqual(r.status_code, 200)
        self.sp.assert_called_once_with('agenda.sp_actualizar_estado_cita', cita_id=1,
                                       estado_nuevo='CONFIRMADA', row_ver=bytes.fromhex('0000000000000001'))
        self.consulta.assert_not_called()

    def test_solicitud_sin_cita_no_vincula_automaticamente(self):
        self.sp.return_value = [{"solicitud_id": 1}]
        r = self.client.post('/api/solicitudes', json={"paciente_id": 10, "examenes": [1]}, headers=self.headers())
        self.assertEqual(r.status_code, 201)
        self.assertIsNone(self.sp.call_args.kwargs['cita_id'])
        self.uno.assert_not_called()

    def test_solicitud_con_vinculo_explicito(self):
        self.sp.return_value = [{"solicitud_id": 1}]
        r = self.client.post('/api/solicitudes', json={"paciente_id": 10, "examenes": [1], "cita_id": 12}, headers=self.headers())
        self.assertEqual(r.status_code, 201)
        self.assertEqual(self.sp.call_args.kwargs['cita_id'], 12)

    def test_vincular_pagada_solo_llama_al_procedimiento_de_vinculo(self):
        for rol in ("MEDICO", "LABORATORISTA", "ADMIN"):
            with self.subTest(rol=rol):
                self.sp.reset_mock()
                r = self.client.put('/api/solicitudes/1/cita', json={"cita_id": 12, "cita_anterior_id": None}, headers=self.headers(rol))
                self.assertEqual(r.status_code, 200)
                self.assertEqual(r.json['total'], 25)
                self.assertEqual(r.json['estado'], 'PAGADA')
                self.sp.assert_called_once_with('laboratorio.sp_vincular_cita', solicitud_id=1, cita_id=12, cita_anterior_id=None)

    def test_desvincular_explicito(self):
        r = self.client.put('/api/solicitudes/1/cita', json={"cita_id": None, "cita_anterior_id": 12}, headers=self.headers())
        self.assertEqual(r.status_code, 200)
        self.assertIsNone(self.sp.call_args.kwargs['cita_id'])
        self.assertEqual(self.sp.call_args.kwargs['cita_anterior_id'], 12)

    def test_vinculo_sin_version_o_id_invalido(self):
        for body in ({"cita_id": 12}, {"cita_anterior_id": None}, {"cita_id": 0, "cita_anterior_id": None}):
            with self.subTest(body=body):
                r = self.client.put('/api/solicitudes/1/cita', json=body, headers=self.headers())
                self.assertEqual(r.status_code, 422)
        self.sp.assert_not_called()

    def test_paciente_no_modifica_vinculos_del_personal(self):
        r = self.client.put('/api/solicitudes/1/cita', json={"cita_id": 12, "cita_anterior_id": None}, headers=self.headers('PACIENTE'))
        self.assertEqual(r.status_code, 403)
        self.sp.assert_not_called()

    def test_conflicto_se_devuelve_sin_reintentar(self):
        self.sp.side_effect = NegocioError(50020, 'El vínculo cambió.')
        r = self.client.put('/api/solicitudes/1/cita', json={"cita_id": 12, "cita_anterior_id": None}, headers=self.headers())
        self.assertEqual(r.status_code, 409)
        self.sp.assert_called_once()

    def test_citas_vinculables_requiere_paciente_y_personal(self):
        self.assertEqual(self.client.get('/api/citas/vinculables', headers=self.headers()).status_code, 422)
        self.assertEqual(self.client.get('/api/citas/vinculables?paciente_id=10', headers=self.headers('PACIENTE')).status_code, 403)
        r = self.client.get('/api/citas/vinculables?paciente_id=10', headers=self.headers('MEDICO'))
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json, [])


if __name__ == '__main__':
    unittest.main()
