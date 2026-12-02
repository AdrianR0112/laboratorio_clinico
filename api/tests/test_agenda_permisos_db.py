"""Regresión optativa con la cuenta SQL real: solo consulta médicos y horarios.

Ejecutar con RUN_SQL_READ_TESTS=1 y la configuración DB_* de rol_api.
No reserva citas ni modifica los permisos de la base.
"""
import os
import unittest


@unittest.skipUnless(os.environ.get('RUN_SQL_READ_TESTS') == '1', 'Requiere conexión SQL explícita')
class AgendaPermisosDBTest(unittest.TestCase):
    def test_directorio_y_horarios_con_usuario_restringido(self):
        from app import create_app
        from app.db import azure

        app = create_app()
        with app.app_context():
            permisos = azure.uno(
                "SELECT HAS_PERMS_BY_NAME('seguridad.usuarios','OBJECT','SELECT') AS lee_usuarios")
            self.assertEqual(permisos['lee_usuarios'], 0, 'Use la cuenta restringida de la API')
        client = app.test_client()
        directorio = client.get('/api/citas/medicos')
        self.assertEqual(directorio.status_code, 200, directorio.get_json())
        medicos = directorio.get_json()
        self.assertTrue(medicos, 'Se necesita al menos un médico activo para comprobar los horarios')
        self.assertEqual(set(medicos[0]), {'medico_id', 'medico', 'especialidad'})
        horarios = client.get('/api/citas/franjas', query_string={'medico_id': medicos[0]['medico_id']})
        self.assertEqual(horarios.status_code, 200, horarios.get_json())
        self.assertEqual(horarios.get_json()['medico_id'], medicos[0]['medico_id'])
        self.assertIsInstance(horarios.get_json()['franjas'], list)
