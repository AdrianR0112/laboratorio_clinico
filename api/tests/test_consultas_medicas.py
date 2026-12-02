"""Autorización y contrato de consultas, sin servicios externos."""
import unittest
from datetime import date
from unittest.mock import patch

from flask import Flask
from flask_jwt_extended import JWTManager, create_access_token
from flask_smorest import Api
from app.errors import NegocioError, registrar_manejadores
from app.routes import citas, examenes


class ConsultasTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = Flask(__name__)
        cls.app.config.update(TESTING=True, API_TITLE='Pruebas', API_VERSION='1', OPENAPI_VERSION='3.0.3',
                              JWT_SECRET_KEY='consultas-test-secret-32-characters')
        JWTManager(cls.app)
        api = Api(cls.app)
        api.register_blueprint(citas.blp)
        api.register_blueprint(examenes.blp)
        registrar_manejadores(cls.app)
        with cls.app.app_context():
            cls.tokens = {rol: create_access_token(identity='1', additional_claims={
                'roles': [rol], 'paciente_id': 10, 'medico_id': 5,
            }) for rol in ('PACIENTE', 'MEDICO', 'LABORATORISTA', 'ADMIN')}

    def setUp(self):
        self.client = self.app.test_client()
        self.sp = self.enterContext(patch.object(citas.azure, 'sp', return_value=[{'cita_id': 1, 'solicitud_id': 2}]))
        self.uno = self.enterContext(patch.object(citas.azure, 'uno', side_effect=lambda *a: {
            'cita_id': 1, 'paciente_id': 10, 'medico_id': 5, 'estado': 'CONFIRMADA', 'row_ver': b'12345678',
        }))
        self.consulta = self.enterContext(patch.object(citas.azure, 'consulta', return_value=[]))
        self.pagina = self.enterContext(patch.object(citas, 'pagina', return_value={'items': [], 'total': 0}))
        self.detalle = self.enterContext(patch.object(examenes, 'solicitud_detalle', return_value={'solicitud_id': 2}))

    def h(self, rol='MEDICO', version=True):
        return {'Authorization': 'Bearer ' + self.tokens[rol], **({'If-Match': '"3132333435363738"'} if version else {})}

    def test_laboratorista_sin_acceso_a_agenda(self):
        for method, url, body in [('get', '/api/citas', None), ('get', '/api/citas/1', None),
                                  ('patch', '/api/citas/1/estado', {'estado': 'ATENDIDA'}),
                                  ('post', '/api/citas/1/cancelar', {}),
                                  ('post', '/api/citas', {'franja_id': 1, 'medico_id': 5, 'paciente_id': 10})]:
            with self.subTest(url=url):
                self.assertEqual(getattr(self.client, method)(url, json=body, headers=self.h('LABORATORISTA')).status_code, 403)
        self.sp.assert_not_called()

    def test_medico_solo_lista_sus_citas(self):
        self.assertEqual(self.client.get('/api/citas', headers=self.h()).status_code, 200)
        sql, params, *_ = self.pagina.call_args.args
        self.assertIn('v.medico_id = ?', sql)
        self.assertEqual(params, [5])
        self.assertEqual(self.client.get('/api/citas?medico_id=6', headers=self.h()).status_code, 403)

    def test_paciente_solo_lista_sus_citas(self):
        self.assertEqual(self.client.get('/api/citas?paciente_id=99', headers=self.h('PACIENTE')).status_code, 200)
        self.assertEqual(self.pagina.call_args.args[1], [10])

    def test_medico_no_lee_ni_modifica_cita_ajena(self):
        self.uno.side_effect = lambda *a: {'cita_id': 1, 'paciente_id': 10, 'medico_id': 6}
        for method, path, body in [('get', '/api/citas/1', None), ('patch', '/api/citas/1/estado', {'estado': 'ATENDIDA'}),
                                   ('post', '/api/citas/1/cancelar', {})]:
            self.assertEqual(getattr(self.client, method)(path, json=body, headers=self.h()).status_code, 404)
        self.sp.assert_not_called()

    def test_medico_finaliza_con_version_y_propietario(self):
        r = self.client.patch('/api/citas/1/estado', json={'estado': 'ATENDIDA'}, headers=self.h())
        self.assertEqual(r.status_code, 200)
        self.sp.assert_called_once_with('agenda.sp_actualizar_estado_cita', cita_id=1, estado_nuevo='ATENDIDA',
                                       row_ver=b'12345678', medico_id=5)
        self.consulta.assert_not_called()

    def test_administrador_no_registra_atencion_clinica(self):
        self.assertEqual(self.client.patch('/api/citas/1/estado', json={'estado': 'ATENDIDA'}, headers=self.h('ADMIN')).status_code, 403)
        self.sp.assert_not_called()

    def test_estado_y_asignacion_exigen_version(self):
        self.assertEqual(self.client.patch('/api/citas/1/estado', json={'estado': 'CONFIRMADA'}, headers=self.h(version=False)).status_code, 428)
        self.assertEqual(self.client.put('/api/citas/1/medico', json={'medico_id': 5}, headers=self.h('ADMIN', False)).status_code, 428)
        self.sp.assert_not_called()

    def test_asignacion_solo_admin(self):
        for rol in ('PACIENTE', 'MEDICO', 'LABORATORISTA'):
            self.assertEqual(self.client.put('/api/citas/1/medico', json={'medico_id': 5}, headers=self.h(rol)).status_code, 403)
        self.assertEqual(self.client.put('/api/citas/1/medico', json={'medico_id': 5}, headers=self.h('ADMIN')).status_code, 200)
        self.sp.assert_called_once_with('agenda.sp_asignar_medico_cita', cita_id=1, medico_id=5, row_ver=b'12345678')

    def test_reserva_exige_medico(self):
        r = self.client.post('/api/citas', json={'franja_id': 1}, headers=self.h('PACIENTE'))
        self.assertEqual(r.status_code, 422)
        self.sp.assert_not_called()

    def test_reserva_gratuita_sin_llamadas_a_pagos(self):
        r = self.client.post('/api/citas', json={'franja_id': 1, 'medico_id': 5}, headers=self.h('PACIENTE'))
        self.assertEqual(r.status_code, 201)
        self.sp.assert_called_once_with('agenda.sp_reservar_cita', paciente_id=10, franja_id=1, medico_id=5,
                                       motivo=None, canal='WEB_FLUTTER')

    def test_medico_no_reserva_en_agenda_ajena(self):
        r = self.client.post('/api/citas', json={'franja_id': 1, 'medico_id': 6, 'paciente_id': 10}, headers=self.h())
        self.assertEqual(r.status_code, 403)
        self.sp.assert_not_called()

    def test_solicitud_independiente_y_rechazo_del_vinculo_antiguo(self):
        r = self.client.post('/api/solicitudes', json={'examenes': [1]}, headers=self.h('PACIENTE'))
        self.assertEqual(r.status_code, 201)
        self.assertNotIn('cita_id', self.sp.call_args.kwargs)
        self.sp.reset_mock()
        r = self.client.post('/api/solicitudes', json={'examenes': [1], 'cita_id': 1}, headers=self.h('PACIENTE'))
        self.assertEqual(r.status_code, 422)
        self.assertEqual(self.client.put('/api/solicitudes/2/cita', json={'cita_id': 1}, headers=self.h()).status_code, 404)
        self.sp.assert_not_called()

    def test_disponibilidad_filtrada_por_medico(self):
        self.assertEqual(self.client.get('/api/citas/franjas').status_code, 422)
        self.uno.side_effect = [{'id': 5}, {'hoy': date(2026, 12, 2)}]
        r = self.client.get('/api/citas/franjas?medico_id=5')
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json['medico_id'], 5)
        self.assertEqual(self.consulta.call_args.args[-1], 5)
        self.assertIn('h.hora_inicio<f.hora_fin', self.consulta.call_args.args[0])

    def test_version_obsoleta_es_conflicto(self):
        self.sp.side_effect = NegocioError(50020, 'La cita cambió.')
        self.assertEqual(self.client.patch('/api/citas/1/estado', json={'estado': 'ATENDIDA'}, headers=self.h()).status_code, 409)
        self.sp.assert_called_once()


if __name__ == '__main__':
    unittest.main()
