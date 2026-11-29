/* =====================================================================
   Script 06: Datos de prueba SINTÉTICOS (ficticios)
   - Catálogos se insertan directamente.
   - Las operaciones (registro, citas, solicitudes, pagos, resultados,
     tratamientos) se ejecutan a través de los PROCEDIMIENTOS ALMACENADOS,
     de modo que los triggers generan auditoría y eventos de outbox reales.
   - Contraseña de TODOS los usuarios de prueba: Lab2026*
     (hash werkzeug pbkdf2:sha256 compatible con werkzeug.security.check_password_hash)
   - Requiere ejecutar antes 00..05.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
GO

EXEC sys.sp_set_session_context @key = N'usuario_id', @value = N'seed';
EXEC sys.sp_set_session_context @key = N'instancia',  @value = N'seed_script';
GO

/* =====================================================================
   1. CATÁLOGOS
   ===================================================================== */
INSERT INTO seguridad.roles (codigo, nombre, descripcion) VALUES
 ('PACIENTE',      N'Paciente',        N'Reserva citas, paga y consulta sus resultados y tratamientos (Flutter).'),
 ('LABORATORISTA', N'Laboratorista',   N'Registra muestras y resultados de exámenes (Angular).'),
 ('MEDICO',        N'Médico tratante', N'Revisa resultados, registra observaciones y tratamientos (Angular).'),
 ('ADMIN',         N'Administrador',   N'Gestiona usuarios, catálogos, reportes y monitoreo (Angular).');

INSERT INTO seguridad.permisos (codigo, modulo, descripcion) VALUES
 ('citas:crear',               'citas',          N'Reservar una cita'),
 ('citas:ver_propias',         'citas',          N'Ver citas propias'),
 ('citas:cancelar',            'citas',          N'Cancelar una cita'),
 ('citas:ver_todas',           'citas',          N'Ver agenda completa'),
 ('citas:gestionar',           'citas',          N'Cambiar estado de citas / generar franjas'),
 ('pagos:crear',               'pagos',          N'Iniciar un pago'),
 ('pagos:ver_propios',         'pagos',          N'Ver pagos propios'),
 ('pagos:ver_todos',           'pagos',          N'Ver todos los pagos'),
 ('pagos:confirmar_manual',    'pagos',          N'Confirmar transferencia/QR manualmente'),
 ('examenes:catalogo',         'examenes',       N'Gestionar catálogo de exámenes'),
 ('solicitudes:crear',         'examenes',       N'Crear solicitudes de exámenes'),
 ('solicitudes:ver_todas',     'examenes',       N'Ver todas las solicitudes'),
 ('muestras:registrar',        'examenes',       N'Registrar toma de muestra'),
 ('resultados:registrar',      'resultados',     N'Registrar resultados'),
 ('resultados:validar',        'resultados',     N'Validar y publicar resultados'),
 ('resultados:ver_propios',    'resultados',     N'Ver resultados propios'),
 ('resultados:ver_todos',      'resultados',     N'Ver todos los resultados'),
 ('resultados:descargar_pdf',  'resultados',     N'Descargar resultados en PDF'),
 ('observaciones:registrar',   'tratamientos',   N'Registrar observaciones médicas'),
 ('tratamientos:registrar',    'tratamientos',   N'Registrar tratamientos'),
 ('tratamientos:ver_propios',  'tratamientos',   N'Ver tratamientos propios'),
 ('tratamientos:ver_todos',    'tratamientos',   N'Ver todos los tratamientos'),
 ('seguimientos:registrar',    'tratamientos',   N'Registrar seguimiento de tratamiento'),
 ('pacientes:ver',             'pacientes',      N'Consultar pacientes'),
 ('pacientes:gestionar',       'pacientes',      N'Crear/editar pacientes'),
 ('usuarios:gestionar',        'seguridad',      N'Administrar usuarios'),
 ('roles:gestionar',           'seguridad',      N'Administrar roles y permisos'),
 ('reportes:generar',          'reportes',       N'Generar reportes administrativos'),
 ('auditoria:ver',             'auditoria',      N'Consultar auditoría y logs'),
 ('replicacion:monitorear',    'replicacion',    N'Monitorear replicación'),
 ('notificaciones:ver',        'notificaciones', N'Consultar notificaciones'),
 ('laboratorio:info_editar',   'laboratorio',    N'Editar información pública del laboratorio');

-- Matriz rol-permiso
INSERT INTO seguridad.rol_permisos (rol_id, permiso_id)
SELECT r.id, p.id
FROM seguridad.roles r
JOIN seguridad.permisos p ON
     (r.codigo = 'PACIENTE' AND p.codigo IN ('citas:crear','citas:ver_propias','citas:cancelar','pagos:crear','pagos:ver_propios',
                                             'resultados:ver_propios','resultados:descargar_pdf','tratamientos:ver_propios'))
  OR (r.codigo = 'LABORATORISTA' AND p.codigo IN ('citas:ver_todas','citas:gestionar','solicitudes:crear','solicitudes:ver_todas',
                                             'muestras:registrar','resultados:registrar','resultados:validar','resultados:ver_todos',
                                             'resultados:descargar_pdf','pacientes:ver','pagos:ver_todos','pagos:confirmar_manual'))
  OR (r.codigo = 'MEDICO' AND p.codigo IN ('citas:ver_todas','solicitudes:crear','solicitudes:ver_todas','resultados:ver_todos',
                                             'resultados:descargar_pdf','observaciones:registrar','tratamientos:registrar',
                                             'tratamientos:ver_todos','seguimientos:registrar','pacientes:ver'))
  OR (r.codigo = 'ADMIN');   -- el administrador tiene todos los permisos

INSERT INTO clinica.especialidades (nombre, descripcion) VALUES
 (N'Medicina General',  N'Atención primaria'),
 (N'Medicina Interna',  N'Enfermedades del adulto'),
 (N'Endocrinología',    N'Diabetes, tiroides y metabolismo'),
 (N'Cardiología',       N'Sistema cardiovascular'),
 (N'Pediatría',         N'Atención infantil'),
 (N'Ginecología',       N'Salud de la mujer');

INSERT INTO laboratorio.info_laboratorio (nombre, ruc, direccion, telefono, email, horario_texto, descripcion, sitio_web)
VALUES (N'Laboratorio Clínico BioAndes (ficticio)', '1890000000001',
        N'Av. Los Chasquis y Río Payamino, Ambato - Ecuador', '032000000', N'contacto@bioandes.test',
        N'Lunes a viernes 07:00-12:00 y 14:00-17:00; sábados 08:00-12:00',
        N'Laboratorio clínico de prueba para el Proyecto Final Integrador de Aplicaciones Distribuidas. Todos los datos son sintéticos.',
        N'https://laboratorio.duckdns.org');

INSERT INTO laboratorio.categorias_examen (nombre, descripcion) VALUES
 (N'Hematología',   N'Estudio de la sangre y coagulación'),
 (N'Bioquímica',    N'Química sanguínea y metabolismo'),
 (N'Inmunología',   N'Pruebas inmunológicas y serológicas'),
 (N'Uroanálisis',   N'Análisis de orina'),
 (N'Coprología',    N'Análisis de heces'),
 (N'Hormonas',      N'Perfil hormonal'),
 (N'Microbiología', N'Cultivos y detección de microorganismos');

DECLARE @tex TABLE (codigo VARCHAR(20), nombre NVARCHAR(150), categoria NVARCHAR(100), precio DECIMAL(10,2),
                    muestra NVARCHAR(50), ayuno BIT, horas INT, preparacion NVARCHAR(500));
INSERT INTO @tex VALUES
 ('HEM-001', N'Biometría hemática completa',            N'Hematología',   8.00,  N'Sangre',    0, 24, NULL),
 ('HEM-002', N'Velocidad de sedimentación globular',    N'Hematología',   4.00,  N'Sangre',    0, 24, NULL),
 ('HEM-003', N'Tiempo de protrombina (TP/INR)',         N'Hematología',   6.00,  N'Sangre',    0, 24, NULL),
 ('HEM-004', N'Grupo sanguíneo y factor Rh',            N'Hematología',   5.00,  N'Sangre',    0, 4,  NULL),
 ('BIO-001', N'Glucosa en ayunas',                      N'Bioquímica',    3.00,  N'Sangre',    1, 12, N'Ayuno de 8 a 12 horas.'),
 ('BIO-002', N'Perfil lipídico',                        N'Bioquímica',    15.00, N'Sangre',    1, 24, N'Ayuno de 12 horas. No consumir alcohol 24 h antes.'),
 ('BIO-003', N'Urea y creatinina',                      N'Bioquímica',    7.00,  N'Sangre',    0, 24, NULL),
 ('BIO-004', N'Ácido úrico',                            N'Bioquímica',    4.00,  N'Sangre',    1, 24, N'Ayuno de 8 horas.'),
 ('BIO-005', N'Hemoglobina glicosilada (HbA1c)',        N'Bioquímica',    12.00, N'Sangre',    0, 48, NULL),
 ('BIO-006', N'Perfil hepático',                        N'Bioquímica',    18.00, N'Sangre',    1, 24, N'Ayuno de 8 horas.'),
 ('BIO-007', N'Electrolitos (Na, K, Cl)',               N'Bioquímica',    12.00, N'Sangre',    0, 24, NULL),
 ('INM-001', N'Proteína C reactiva (PCR)',              N'Inmunología',   8.00,  N'Sangre',    0, 24, NULL),
 ('INM-002', N'VIH 1/2 prueba rápida',                  N'Inmunología',   10.00, N'Sangre',    0, 4,  NULL),
 ('INM-003', N'VDRL',                                   N'Inmunología',   6.00,  N'Sangre',    0, 24, NULL),
 ('INM-004', N'Antígeno prostático específico (PSA)',   N'Inmunología',   15.00, N'Sangre',    0, 48, N'Evitar ejercicio intenso 48 h antes.'),
 ('URO-001', N'Elemental y microscópico de orina (EMO)',N'Uroanálisis',   5.00,  N'Orina',     0, 12, N'Primera orina de la mañana, chorro medio.'),
 ('URO-002', N'Prueba de embarazo en orina (hCG)',      N'Uroanálisis',   5.00,  N'Orina',     0, 2,  N'Primera orina de la mañana.'),
 ('COP-001', N'Coproparasitario',                       N'Coprología',    5.00,  N'Heces',     0, 24, N'Muestra en frasco estéril.'),
 ('HOR-001', N'Hormona estimulante de tiroides (TSH)',  N'Hormonas',      12.00, N'Sangre',    0, 48, NULL),
 ('HOR-002', N'T4 libre',                               N'Hormonas',      12.00, N'Sangre',    0, 48, NULL),
 ('HOR-003', N'Vitamina D 25-OH',                       N'Hormonas',      25.00, N'Sangre',    0, 72, NULL),
 ('MIC-001', N'Urocultivo',                             N'Microbiología', 15.00, N'Orina',     0, 72, N'Orina en frasco estéril, sin antibióticos previos.'),
 ('MIC-002', N'Antígeno SARS-CoV-2',                    N'Microbiología', 15.00, N'Hisopado',  0, 2,  NULL);

INSERT INTO laboratorio.tipos_examen (codigo, nombre, categoria_id, precio, tipo_muestra, requiere_ayuno, preparacion, tiempo_entrega_horas)
SELECT t.codigo, t.nombre, c.id, t.precio, t.muestra, t.ayuno, t.preparacion, t.horas
FROM @tex t JOIN laboratorio.categorias_examen c ON c.nombre = t.categoria;

DECLARE @par TABLE (codigo VARCHAR(20), nombre NVARCHAR(100), unidad NVARCHAR(30),
                    vmin DECIMAL(12,4), vmax DECIMAL(12,4), ref NVARCHAR(150), orden SMALLINT);
INSERT INTO @par VALUES
 ('HEM-001', N'Hemoglobina',          N'g/dL',        12.0,  17.5,  NULL, 1),
 ('HEM-001', N'Hematocrito',          N'%',           36.0,  52.0,  NULL, 2),
 ('HEM-001', N'Leucocitos',           N'x10^3/uL',    4.5,   11.0,  NULL, 3),
 ('HEM-001', N'Plaquetas',            N'x10^3/uL',    150,   450,   NULL, 4),
 ('HEM-001', N'Eritrocitos',          N'x10^6/uL',    4.2,   6.1,   NULL, 5),
 ('HEM-002', N'VSG',                  N'mm/h',        0,     20,    NULL, 1),
 ('HEM-003', N'Tiempo de protrombina',N'seg',         11.0,  13.5,  NULL, 1),
 ('HEM-003', N'INR',                  NULL,           0.8,   1.2,   NULL, 2),
 ('HEM-004', N'Grupo y factor',       NULL,           NULL,  NULL,  N'Informativo', 1),
 ('BIO-001', N'Glucosa',              N'mg/dL',       70,    100,   NULL, 1),
 ('BIO-002', N'Colesterol total',     N'mg/dL',       NULL,  200,   NULL, 1),
 ('BIO-002', N'Colesterol HDL',       N'mg/dL',       40,    60,    NULL, 2),
 ('BIO-002', N'Colesterol LDL',       N'mg/dL',       NULL,  130,   NULL, 3),
 ('BIO-002', N'Triglicéridos',        N'mg/dL',       NULL,  150,   NULL, 4),
 ('BIO-003', N'Urea',                 N'mg/dL',       15,    45,    NULL, 1),
 ('BIO-003', N'Creatinina',           N'mg/dL',       0.6,   1.3,   NULL, 2),
 ('BIO-004', N'Ácido úrico',          N'mg/dL',       3.4,   7.0,   NULL, 1),
 ('BIO-005', N'HbA1c',                N'%',           4.0,   5.6,   NULL, 1),
 ('BIO-006', N'TGO (AST)',            N'U/L',         5,     40,    NULL, 1),
 ('BIO-006', N'TGP (ALT)',            N'U/L',         7,     56,    NULL, 2),
 ('BIO-006', N'Bilirrubina total',    N'mg/dL',       0.1,   1.2,   NULL, 3),
 ('BIO-006', N'Fosfatasa alcalina',   N'U/L',         44,    147,   NULL, 4),
 ('BIO-007', N'Sodio',                N'mEq/L',       135,   145,   NULL, 1),
 ('BIO-007', N'Potasio',              N'mEq/L',       3.5,   5.1,   NULL, 2),
 ('BIO-007', N'Cloro',                N'mEq/L',       98,    107,   NULL, 3),
 ('INM-001', N'PCR',                  N'mg/L',        0,     10,    NULL, 1),
 ('INM-002', N'Anticuerpos VIH 1/2',  NULL,           NULL,  NULL,  N'No reactivo', 1),
 ('INM-003', N'VDRL',                 NULL,           NULL,  NULL,  N'No reactivo', 1),
 ('INM-004', N'PSA total',            N'ng/mL',       0,     4.0,   NULL, 1),
 ('URO-001', N'pH',                   NULL,           5.0,   8.0,   NULL, 1),
 ('URO-001', N'Densidad',             NULL,           1.005, 1.030, NULL, 2),
 ('URO-001', N'Proteínas',            NULL,           NULL,  NULL,  N'Negativo', 3),
 ('URO-001', N'Glucosa en orina',     NULL,           NULL,  NULL,  N'Negativo', 4),
 ('URO-001', N'Leucocitos por campo', N'/campo',      0,     5,     NULL, 5),
 ('URO-001', N'Bacterias',            NULL,           NULL,  NULL,  N'Ausente', 6),
 ('URO-002', N'hCG cualitativa',      NULL,           NULL,  NULL,  N'Informativo', 1),
 ('COP-001', N'Parásitos',            NULL,           NULL,  NULL,  N'Ausente', 1),
 ('COP-001', N'Sangre oculta',        NULL,           NULL,  NULL,  N'Negativo', 2),
 ('HOR-001', N'TSH',                  N'uUI/mL',      0.4,   4.0,   NULL, 1),
 ('HOR-002', N'T4 libre',             N'ng/dL',       0.8,   1.8,   NULL, 1),
 ('HOR-003', N'Vitamina D',           N'ng/mL',       30,    100,   NULL, 1),
 ('MIC-001', N'Crecimiento bacteriano',NULL,          NULL,  NULL,  N'Sin crecimiento', 1),
 ('MIC-002', N'Antígeno SARS-CoV-2',  NULL,           NULL,  NULL,  N'Negativo', 1);

INSERT INTO laboratorio.parametros_examen (tipo_examen_id, nombre, unidad, valor_min, valor_max, referencia_texto, orden)
SELECT t.id, p.nombre, p.unidad, p.vmin, p.vmax, p.ref, p.orden
FROM @par p JOIN laboratorio.tipos_examen t ON t.codigo = p.codigo;

-- Horario: L-V 07:00-12:00 (3 cupos/30 min) y 14:00-17:00 (2 cupos); sábado 08:00-12:00 (2 cupos)
INSERT INTO agenda.horarios_atencion (dia_semana, hora_inicio, hora_fin, duracion_slot_min, capacidad_por_slot)
SELECT d.dia, v.hi, v.hf, 30, v.cap
FROM (VALUES (1),(2),(3),(4),(5)) d(dia)
CROSS JOIN (VALUES (CAST('07:00' AS TIME(0)), CAST('12:00' AS TIME(0)), 3),
                   (CAST('14:00' AS TIME(0)), CAST('17:00' AS TIME(0)), 2)) v(hi, hf, cap)
UNION ALL
SELECT 6, '08:00', '12:00', 30, 2;

INSERT INTO pagos.metodos_pago (codigo, nombre, es_pasarela) VALUES
 ('PAYPAL_SANDBOX',   N'PayPal (sandbox)',                  1),
 ('TRANSFERENCIA',    N'Transferencia bancaria',            0),
 ('QR',               N'Pago con código QR',                0),
 ('EFECTIVO',         N'Efectivo en ventanilla',            0);

INSERT INTO notificaciones.plantillas (codigo, asunto, cuerpo_html) VALUES
 ('CITA_CONFIRMADA',      N'Cita reservada {{codigo}}',
  N'<p>Hola {{nombre}},</p><p>Su cita <b>{{codigo}}</b> fue reservada para el <b>{{fecha}}</b> a las <b>{{hora}}</b>.</p><p>Laboratorio Clínico BioAndes</p>'),
 ('PAGO_APROBADO',        N'Pago aprobado {{pago}}',
  N'<p>Hola {{nombre}},</p><p>Su pago <b>{{pago}}</b> por <b>${{monto}}</b> fue aprobado. Ya puede acercarse a la toma de muestras.</p>'),
 ('PAGO_RECHAZADO',       N'Pago no completado {{pago}}',
  N'<p>Hola {{nombre}},</p><p>Su pago <b>{{pago}}</b> quedó en estado <b>{{estado}}</b>. Motivo: {{motivo}}. Puede intentarlo nuevamente desde el portal.</p>'),
 ('RESULTADO_DISPONIBLE', N'Resultados disponibles - {{examen}}',
  N'<p>Hola {{nombre}},</p><p>Los resultados de <b>{{examen}}</b> (solicitud {{solicitud}}) ya están disponibles en el portal del paciente.</p>'),
 ('TRATAMIENTO_ASIGNADO', N'Nuevo tratamiento registrado',
  N'<p>Hola {{nombre}},</p><p>El/la Dr(a). {{medico}} registró un tratamiento: <b>{{diagnostico}}</b>. Revise las indicaciones en el portal.</p>');

INSERT INTO replicacion.sync_checkpoint (destino, ultimo_id) VALUES ('SUPABASE', 0), ('MONGO', 0), ('MONGO_AUDITORIA', 0);
GO

/* =====================================================================
   2. USUARIOS: administrador, médicos, laboratoristas y pacientes
   ===================================================================== */
DECLARE @hash NVARCHAR(255) = N'pbkdf2:sha256:600000$LabSeedSalt2026x$6b63187a357490f5a30291cd0800e19d855055fd691d16a604c380d7cbe9e3d2';
DECLARE @uid INT, @pid INT;

EXEC seguridad.sp_crear_personal @rol_codigo = 'ADMIN', @email = N'admin@bioandes.test', @password_hash = @hash,
     @cedula = '1800000001', @nombres = N'Andrea', @apellidos = N'Villacís Mora',
     @usuario_id = @uid OUTPUT, @personal_id = @pid OUTPUT;

DECLARE @med TABLE (n INT IDENTITY, cedula VARCHAR(13), nombres NVARCHAR(100), apellidos NVARCHAR(100), esp NVARCHAR(100), reg VARCHAR(30));
INSERT INTO @med (cedula, nombres, apellidos, esp, reg) VALUES
 ('1800000011', N'Carlos',   N'Pérez Salazar',   N'Medicina General', 'MSP-MG-10011'),
 ('1800000012', N'Lucía',    N'Andrade Torres',  N'Medicina Interna', 'MSP-MI-10012'),
 ('1800000013', N'Fernando', N'Cevallos Ruiz',   N'Endocrinología',   'MSP-EN-10013'),
 ('1800000014', N'María',    N'Paredes Lozada',  N'Cardiología',      'MSP-CA-10014'),
 ('1800000015', N'Jorge',    N'Naranjo Vega',    N'Ginecología',      'MSP-GI-10015');

DECLARE @i INT = 1, @c VARCHAR(13), @nom NVARCHAR(100), @ape NVARCHAR(100), @esp INT, @reg VARCHAR(30), @mail NVARCHAR(150);
WHILE @i <= 5
BEGIN
    SELECT @c = cedula, @nom = nombres, @ape = apellidos, @reg = reg,
           @esp = (SELECT id FROM clinica.especialidades e WHERE e.nombre = m.esp)
    FROM @med m WHERE n = @i;
    SET @mail = CONCAT(N'medico', @i, N'@bioandes.test');
    EXEC seguridad.sp_crear_personal @rol_codigo = 'MEDICO', @email = @mail, @password_hash = @hash,
         @cedula = @c, @nombres = @nom, @apellidos = @ape, @telefono = '0990000000',
         @especialidad_id = @esp, @registro_profesional = @reg,
         @usuario_id = @uid OUTPUT, @personal_id = @pid OUTPUT;
    SET @i += 1;
END

DECLARE @lab TABLE (n INT IDENTITY, cedula VARCHAR(13), nombres NVARCHAR(100), apellidos NVARCHAR(100), area NVARCHAR(80), reg VARCHAR(30));
INSERT INTO @lab (cedula, nombres, apellidos, area, reg) VALUES
 ('1800000021', N'Diana',   N'Sánchez Espín',  N'Hematología',   'LAB-2021'),
 ('1800000022', N'Pablo',   N'Guevara Núñez',  N'Bioquímica',    'LAB-2022'),
 ('1800000023', N'Sofía',   N'Mena Castillo',  N'Inmunología',   'LAB-2023'),
 ('1800000024', N'Esteban', N'Ortiz Barrera',  N'Microbiología', 'LAB-2024');

SET @i = 1;
DECLARE @area NVARCHAR(80);
WHILE @i <= 4
BEGIN
    SELECT @c = cedula, @nom = nombres, @ape = apellidos, @reg = reg, @area = area FROM @lab WHERE n = @i;
    SET @mail = CONCAT(N'laboratorista', @i, N'@bioandes.test');
    EXEC seguridad.sp_crear_personal @rol_codigo = 'LABORATORISTA', @email = @mail, @password_hash = @hash,
         @cedula = @c, @nombres = @nom, @apellidos = @ape, @telefono = '0980000000',
         @registro_profesional = @reg, @area = @area,
         @usuario_id = @uid OUTPUT, @personal_id = @pid OUTPUT;
    SET @i += 1;
END

-- 25 pacientes con cuenta (portal Flutter)
DECLARE @pac TABLE (n INT IDENTITY, cedula VARCHAR(13), nombres NVARCHAR(100), apellidos NVARCHAR(100),
                    fnac DATE, sexo CHAR(1), sangre VARCHAR(3), alergias NVARCHAR(500));
INSERT INTO @pac (cedula, nombres, apellidos, fnac, sexo, sangre, alergias) VALUES
 ('1850000001', N'Juan',      N'Moreno Castro',     '1985-03-12', 'M', 'O+',  NULL),
 ('1850000002', N'Gabriela',  N'Ríos Benítez',      '1990-07-25', 'F', 'A+',  N'Penicilina'),
 ('1850000003', N'Luis',      N'Herrera Quispe',    '1978-11-02', 'M', 'B+',  NULL),
 ('1850000004', N'Carolina',  N'Vásquez León',      '1995-01-18', 'F', 'O+',  NULL),
 ('1850000005', N'Diego',     N'Chávez Robalino',   '1969-05-30', 'M', 'A-',  N'Sulfas'),
 ('1850000006', N'Valeria',   N'Pazmiño Ortega',    '2001-09-14', 'F', 'O-',  NULL),
 ('1850000007', N'Andrés',    N'Lema Tixe',         '1988-12-03', 'M', 'O+',  NULL),
 ('1850000008', N'Daniela',   N'Freire Acosta',     '1993-04-21', 'F', 'AB+', NULL),
 ('1850000009', N'Ricardo',   N'Mayorga Silva',     '1975-08-08', 'M', 'A+',  N'Ibuprofeno'),
 ('1850000010', N'Paola',     N'Jácome Villalba',   '1982-02-27', 'F', 'B-',  NULL),
 ('1850000011', N'Sebastián', N'Toapanta Guamán',   '1999-06-11', 'M', 'O+',  NULL),
 ('1850000012', N'Natalia',   N'Cisneros Yépez',    '1987-10-05', 'F', 'A+',  NULL),
 ('1850000013', N'Mateo',     N'Altamirano Paz',    '2005-03-19', 'M', 'O+',  NULL),
 ('1850000014', N'Camila',    N'Proaño Bravo',      '1991-12-29', 'F', 'B+',  N'Látex'),
 ('1850000015', N'Héctor',    N'Sarango Ludeña',    '1960-07-07', 'M', 'A+',  NULL),
 ('1850000016', N'Isabel',    N'Carrillo Gómez',    '1972-01-23', 'F', 'O+',  NULL),
 ('1850000017', N'Fabián',    N'Ruales Tapia',      '1984-09-16', 'M', 'AB-', NULL),
 ('1850000018', N'Mónica',    N'Escobar Viteri',    '1996-05-02', 'F', 'O+',  NULL),
 ('1850000019', N'Tomás',     N'Zambrano Loor',     '1979-11-28', 'M', 'A-',  NULL),
 ('1850000020', N'Elena',     N'Bustos Rivadeneira','1968-04-10', 'F', 'O+',  N'Aspirina'),
 ('1850000021', N'Kevin',     N'Chiluisa Pilla',    '2000-08-20', 'M', 'B+',  NULL),
 ('1850000022', N'Verónica',  N'Salinas Ponce',     '1989-02-14', 'F', 'A+',  NULL),
 ('1850000023', N'Iván',      N'Guerrero Saltos',   '1976-06-06', 'M', 'O+',  NULL),
 ('1850000024', N'Patricia',  N'Montalvo Arias',    '1994-10-31', 'F', 'O-',  NULL),
 ('1850000025', N'Álvaro',    N'Endara Cruz',       '1958-12-15', 'M', 'A+',  NULL);

DECLARE @fn DATE, @sx CHAR(1), @sg VARCHAR(3), @al NVARCHAR(500), @tel VARCHAR(15);
SET @i = 1;
WHILE @i <= 25
BEGIN
    SELECT @c = cedula, @nom = nombres, @ape = apellidos, @fn = fnac, @sx = sexo, @sg = sangre, @al = alergias
    FROM @pac WHERE n = @i;
    SET @mail = CONCAT(N'paciente', RIGHT(CONCAT('0', @i), 2), N'@correo.test');
    SET @tel  = CONCAT('09', RIGHT(CONCAT('00000000', 70000000 + @i), 8));
    EXEC seguridad.sp_registrar_paciente @email = @mail, @password_hash = @hash, @cedula = @c,
         @nombres = @nom, @apellidos = @ape, @fecha_nacimiento = @fn, @sexo = @sx, @telefono = @tel,
         @direccion = N'Ambato, Tungurahua', @tipo_sangre = @sg, @alergias = @al,
         @contacto_emergencia = N'Familiar - 0999999999',
         @usuario_id = @uid OUTPUT, @paciente_id = @pid OUTPUT;
    SET @i += 1;
END

-- 2 pacientes registrados en ventanilla, sin cuenta en el portal
INSERT INTO clinica.pacientes (cedula, nombres, apellidos, fecha_nacimiento, sexo, telefono, tipo_sangre)
VALUES ('1850000026', N'Rosa',  N'Llerena Chicaiza', '1950-03-03', 'F', '0970000026', 'O+'),
       ('1850000027', N'Víctor',N'Coello Andrango',  '2010-09-09', 'M', '0970000027', NULL);
GO

/* =====================================================================
   3. AGENDA: franjas (21 días atrás a 14 días adelante) y citas
   ===================================================================== */
DECLARE @hoy DATE = CAST(dbo.fn_ahora_local() AS DATE);
DECLARE @desde DATE = DATEADD(DAY, -21, @hoy), @hasta DATE = DATEADD(DAY, 14, @hoy);
EXEC agenda.sp_generar_franjas @desde = @desde, @hasta = @hasta;

-- Citas históricas (franjas pasadas): se insertan directamente porque el SP
-- (correctamente) impide reservar en el pasado. El cupo se recalcula al final.
DECLARE @k INT = 0, @pac_id INT, @franja INT, @estado VARCHAR(12), @n BIGINT, @codigo VARCHAR(20);
WHILE @k < 35
BEGIN
    SET @pac_id = (@k % 25) + 1;
    SELECT @franja = id FROM agenda.franjas_horarias
    WHERE fecha < @hoy
    ORDER BY fecha, hora_inicio
    OFFSET (@k * 7) ROWS FETCH NEXT 1 ROWS ONLY;

    SET @estado = CASE WHEN @k % 10 = 9 THEN 'CANCELADA' WHEN @k % 10 = 4 THEN 'NO_ASISTIO' ELSE 'ATENDIDA' END;
    SET @n = NEXT VALUE FOR agenda.seq_cita;
    SET @codigo = CONCAT('CIT-', RIGHT(CONCAT('000000', @n), 6));

    INSERT INTO agenda.citas (codigo, paciente_id, franja_id, estado, motivo, canal, cancelada_en, motivo_cancelacion)
    VALUES (@codigo, @pac_id, @franja, @estado, N'Control de laboratorio',
            CASE WHEN @k % 3 = 0 THEN 'VENTANILLA' ELSE 'WEB_FLUTTER' END,
            CASE WHEN @estado = 'CANCELADA' THEN SYSUTCDATETIME() END,
            CASE WHEN @estado = 'CANCELADA' THEN N'Paciente no podía asistir' END);
    SET @k += 1;
END

-- Citas futuras mediante el procedimiento con control de concurrencia
DECLARE @cita INT;
SET @k = 0;
WHILE @k < 18
BEGIN
    SET @pac_id = (@k % 15) + 1;
    SELECT @franja = franja_id FROM agenda.vw_franjas_disponibles
    ORDER BY fecha, hora_inicio
    OFFSET (@k * 3) ROWS FETCH NEXT 1 ROWS ONLY;

    EXEC agenda.sp_reservar_cita @paciente_id = @pac_id, @franja_id = @franja,
         @motivo = N'Exámenes de rutina', @canal = 'WEB_FLUTTER',
         @cita_id = @cita OUTPUT, @codigo = @codigo OUTPUT;
    IF @k IN (13, 14)
        EXEC agenda.sp_cancelar_cita @cita_id = @cita, @motivo = N'Reprogramación solicitada por el paciente';
    SET @k += 1;
END
GO

/* =====================================================================
   4. SOLICITUDES DE EXÁMENES (a partir de las citas atendidas)
   ===================================================================== */
DECLARE @combo TABLE (combo INT, codigo VARCHAR(20));
INSERT INTO @combo VALUES
 (0,'HEM-001'),(0,'BIO-001'),
 (1,'BIO-002'),(1,'BIO-001'),
 (2,'URO-001'),
 (3,'HEM-001'),(3,'BIO-003'),(3,'URO-001'),
 (4,'HOR-001'),(4,'HOR-002'),
 (5,'BIO-005'),(5,'BIO-001'),
 (6,'BIO-006'),
 (7,'INM-001'),(7,'HEM-002'),
 (8,'COP-001'),(8,'URO-001'),
 (9,'HOR-003'),(9,'BIO-007');

DECLARE @cita_id INT, @pac_id INT, @n INT = 0, @json NVARCHAR(MAX), @medico INT, @sol INT, @codigo VARCHAR(20),
        @prioridad VARCHAR(8);
DECLARE cur_citas CURSOR LOCAL FAST_FORWARD FOR
    SELECT c.id, c.paciente_id FROM agenda.citas c WHERE c.estado = 'ATENDIDA' ORDER BY c.id;
OPEN cur_citas;
FETCH NEXT FROM cur_citas INTO @cita_id, @pac_id;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @json = (SELECT t.id AS tipo_examen_id
                 FROM @combo cb JOIN laboratorio.tipos_examen t ON t.codigo = cb.codigo
                 WHERE cb.combo = @n % 10 FOR JSON PATH);
    SET @medico = (@n % 5) + 1;
    SET @prioridad = CASE WHEN @n % 6 = 0 THEN 'URGENTE' ELSE 'NORMAL' END;
    EXEC laboratorio.sp_crear_solicitud @paciente_id = @pac_id, @examenes_json = @json,
         @medico_solicitante_id = @medico, @cita_id = @cita_id,
         @prioridad = @prioridad,
         @solicitud_id = @sol OUTPUT, @codigo = @codigo OUTPUT;
    SET @n += 1;
    FETCH NEXT FROM cur_citas INTO @cita_id, @pac_id;
END
CLOSE cur_citas; DEALLOCATE cur_citas;

-- Solicitudes sin cita (ventanilla / orden médica directa) que quedan pendientes de pago
SET @json = (SELECT id AS tipo_examen_id FROM laboratorio.tipos_examen WHERE codigo IN ('INM-004','BIO-004') FOR JSON PATH);
EXEC laboratorio.sp_crear_solicitud @paciente_id = 26, @examenes_json = @json, @medico_solicitante_id = 2,
     @observaciones = N'Paciente de ventanilla', @solicitud_id = @sol OUTPUT, @codigo = @codigo OUTPUT;
SET @json = (SELECT id AS tipo_examen_id FROM laboratorio.tipos_examen WHERE codigo IN ('HEM-004','HEM-001') FOR JSON PATH);
EXEC laboratorio.sp_crear_solicitud @paciente_id = 27, @examenes_json = @json, @descuento = 2.00,
     @observaciones = N'Descuento por convenio escolar', @solicitud_id = @sol OUTPUT, @codigo = @codigo OUTPUT;
GO

/* =====================================================================
   5. PAGOS (aprobados, rechazados con reintento, pendientes y expirados)
   ===================================================================== */
DECLARE @sol INT, @n INT = 0, @pago INT, @pcod VARCHAR(20), @metodo VARCHAR(20), @key VARCHAR(64),
        @ref VARCHAR(120), @evt VARCHAR(120), @payload NVARCHAR(MAX), @origen VARCHAR(10);
DECLARE cur_sol CURSOR LOCAL FAST_FORWARD FOR
    SELECT id FROM laboratorio.solicitudes_examen WHERE cita_id IS NOT NULL ORDER BY id;
OPEN cur_sol;
FETCH NEXT FROM cur_sol INTO @sol;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @metodo = CASE @n % 3 WHEN 0 THEN 'PAYPAL_SANDBOX' WHEN 1 THEN 'TRANSFERENCIA' ELSE 'QR' END;
    SET @key = CONCAT('seed-', @sol, '-1');

    IF @n % 11 = 10
    BEGIN
        -- Caso: pago expirado (no confirmado en el plazo) -> la solicitud queda pendiente
        EXEC pagos.sp_iniciar_pago @solicitud_id = @sol, @metodo_codigo = 'PAYPAL_SANDBOX', @idempotency_key = @key,
             @minutos_expiracion = -5, @pago_id = @pago OUTPUT, @codigo = @pcod OUTPUT;
    END
    ELSE
    BEGIN
        EXEC pagos.sp_iniciar_pago @solicitud_id = @sol, @metodo_codigo = @metodo, @idempotency_key = @key,
             @pago_id = @pago OUTPUT, @codigo = @pcod OUTPUT;

        IF @metodo = 'PAYPAL_SANDBOX'
        BEGIN
            -- Orden de PayPal (sandbox) creada para el pago
            SET @ref = CONCAT('SEED-PAYPAL-', @pago);
            EXEC pagos.sp_asignar_referencia_pago @pago_id = @pago, @referencia_externa = @ref,
                 @url_checkout = N'https://www.sandbox.paypal.com/checkoutnow';
        END
        ELSE
        BEGIN
            -- Transferencia / QR: el paciente reporta su comprobante
            SET @ref = CONCAT('COMP-SEED-', @pago);
            SET @payload = (SELECT @ref AS comprobante, N'Banco de Pruebas' AS banco_origen FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            EXEC pagos.sp_asignar_referencia_pago @pago_id = @pago, @referencia_externa = @ref, @payload_json = @payload;
        END

        IF @n % 9 = 8
        BEGIN
            -- Caso: rechazado (PayPal declina el medio de pago o el laboratorio rechaza el comprobante)
            --       y luego reintento aprobado con QR
            SET @evt = CONCAT('evt_seed_', @pago, '_rej');
            SET @origen = CASE WHEN @metodo = 'PAYPAL_SANDBOX' THEN 'WEBHOOK' ELSE 'MANUAL' END;
            SET @payload = (SELECT CASE WHEN @metodo = 'PAYPAL_SANDBOX' THEN 'INSTRUMENT_DECLINED' ELSE 'COMPROBANTE_INVALIDO' END AS codigo,
                                   @pcod AS pago FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            EXEC pagos.sp_confirmar_pago @pago_id = @pago, @estado_nuevo = 'RECHAZADO', @origen = @origen,
                 @evento_externo_id = @evt, @payload_json = @payload,
                 @motivo_rechazo = N'Pago no aprobado (PayPal declinó el medio de pago / comprobante no válido)';

            SET @key = CONCAT('seed-', @sol, '-2');
            EXEC pagos.sp_iniciar_pago @solicitud_id = @sol, @metodo_codigo = 'QR', @idempotency_key = @key,
                 @pago_id = @pago OUTPUT, @codigo = @pcod OUTPUT;
            EXEC pagos.sp_confirmar_pago @pago_id = @pago, @estado_nuevo = 'APROBADO', @origen = 'MANUAL',
                 @payload_json = N'{"verificado_por":"laboratorista1@bioandes.test","comprobante":"QR-SEED"}';
        END
        ELSE IF @n % 13 = 12
        BEGIN
            -- Caso: rechazado sin reintento (solicitud sigue PENDIENTE_PAGO)
            SET @evt = CONCAT('evt_seed_', @pago, '_rej');
            SET @origen = CASE WHEN @metodo = 'PAYPAL_SANDBOX' THEN 'WEBHOOK' ELSE 'MANUAL' END;
            EXEC pagos.sp_confirmar_pago @pago_id = @pago, @estado_nuevo = 'RECHAZADO', @origen = @origen,
                 @evento_externo_id = @evt, @payload_json = N'{"codigo":"PAGO_NO_ACREDITADO"}',
                 @motivo_rechazo = N'El pago no se acreditó';
        END
        ELSE IF @n = 3
        BEGIN
            -- Caso: pago en proceso todavía no confirmado (queda PENDIENTE/PROCESANDO)
            PRINT CONCAT('Pago sin confirmar (pendiente): ', @pcod);
        END
        ELSE
        BEGIN
            SET @evt = CONCAT('evt_seed_', @pago, '_ok');
            SET @payload = (SELECT 'COMPLETED' AS status, @pcod AS pago, @metodo AS metodo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            SET @origen = CASE WHEN @metodo IN ('TRANSFERENCIA','QR') THEN 'MANUAL' ELSE 'WEBHOOK' END;
            EXEC pagos.sp_confirmar_pago @pago_id = @pago, @estado_nuevo = 'APROBADO',
                 @origen = @origen,
                 @evento_externo_id = @evt, @payload_json = @payload;
            -- Demostración de idempotencia: el mismo webhook llega dos veces -> DUPLICADO, sin efectos
            IF @n = 0
                EXEC pagos.sp_confirmar_pago @pago_id = @pago, @estado_nuevo = 'APROBADO', @origen = 'WEBHOOK',
                     @evento_externo_id = @evt, @payload_json = @payload;
        END
    END

    SET @n += 1;
    FETCH NEXT FROM cur_sol INTO @sol;
END
CLOSE cur_sol; DEALLOCATE cur_sol;

-- Job de expiración (marca EXPIRADO los pagos vencidos)
EXEC pagos.sp_expirar_pagos_pendientes;
GO

/* =====================================================================
   6. PROCESAMIENTO EN LABORATORIO: muestras, resultados y publicación
   ===================================================================== */
DECLARE @det INT, @tipo INT, @sol INT, @lab INT, @json NVARCHAR(MAX), @fuera BIT, @res INT, @muestra VARCHAR(20),
        @conclusion NVARCHAR(1000), @n INT = 0, @validador INT;
DECLARE cur_det CURSOR LOCAL FAST_FORWARD FOR
    SELECT d.id, d.tipo_examen_id, d.solicitud_id
    FROM laboratorio.solicitud_detalle d
    JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id
    WHERE s.estado = 'PAGADA'
      AND s.id % 8 <> 0              -- algunas solicitudes pagadas quedan sin procesar
    ORDER BY d.id;
OPEN cur_det;
FETCH NEXT FROM cur_det INTO @det, @tipo, @sol;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @lab = (@n % 4) + 1;
    SET @fuera = CASE WHEN @det % 4 = 0 THEN 1 ELSE 0 END;
    SET @muestra = NULL;

    EXEC laboratorio.sp_registrar_muestra @detalle_id = @det, @laboratorista_id = @lab, @codigo_muestra = @muestra OUTPUT;

    SET @json = (
        SELECT p.id AS parametro_id,
               CASE WHEN p.valor_min IS NOT NULL OR p.valor_max IS NOT NULL THEN
                    CAST(ROUND(CASE WHEN @fuera = 1 THEN COALESCE(p.valor_max, p.valor_min) * 1.25 + 1
                                    ELSE (COALESCE(p.valor_min, 0) + COALESCE(p.valor_max, p.valor_min * 2)) / 2 END, 2)
                         AS DECIMAL(12,4)) END AS valor_numerico,
               CASE WHEN p.valor_min IS NULL AND p.valor_max IS NULL THEN
                    CASE WHEN p.referencia_texto = N'Informativo' AND p.nombre LIKE N'Grupo%' THEN N'O Rh+'
                         WHEN p.referencia_texto = N'Informativo' THEN N'Negativo'
                         WHEN @fuera = 1 THEN N'Positivo'
                         ELSE p.referencia_texto END END AS valor_texto
        FROM laboratorio.parametros_examen p
        WHERE p.tipo_examen_id = @tipo
        ORDER BY p.orden
        FOR JSON PATH);

    SET @conclusion = CASE WHEN @fuera = 1 THEN N'Valores fuera del rango de referencia. Se sugiere control con el médico tratante.'
                           ELSE N'Valores dentro de los rangos de referencia.' END;

    EXEC laboratorio.sp_registrar_resultado @detalle_id = @det, @laboratorista_id = @lab, @valores_json = @json,
         @conclusion = @conclusion, @resultado_id = @res OUTPUT;

    -- La mayoría se validan y publican; cada 6 detalles uno queda en BORRADOR (pendiente de validación)
    IF @det % 6 <> 0
    BEGIN
        SET @validador = ((@n + 1) % 4) + 1;
        EXEC laboratorio.sp_validar_publicar_resultado @resultado_id = @res, @validado_por = @validador;
    END

    SET @n += 1;
    FETCH NEXT FROM cur_det INTO @det, @tipo, @sol;
END
CLOSE cur_det; DEALLOCATE cur_det;

-- Corrección de un resultado publicado (versión 2 -> estado CORREGIDO)
DECLARE @res_corr INT, @det_corr INT, @tipo_corr INT;
SELECT TOP (1) @res_corr = r.id, @det_corr = r.detalle_id, @tipo_corr = d.tipo_examen_id
FROM laboratorio.resultados r JOIN laboratorio.solicitud_detalle d ON d.id = r.detalle_id
WHERE r.estado = 'PUBLICADO' ORDER BY r.id;

SET @json = (SELECT p.id AS parametro_id,
                    CASE WHEN p.valor_min IS NOT NULL OR p.valor_max IS NOT NULL
                         THEN CAST(COALESCE(p.valor_min, 0) + 0.1 AS DECIMAL(12,4)) END AS valor_numerico,
                    CASE WHEN p.valor_min IS NULL AND p.valor_max IS NULL THEN COALESCE(p.referencia_texto, N'Negativo') END AS valor_texto
             FROM laboratorio.parametros_examen p WHERE p.tipo_examen_id = @tipo_corr FOR JSON PATH);
EXEC laboratorio.sp_registrar_resultado @detalle_id = @det_corr, @laboratorista_id = 1, @valores_json = @json,
     @conclusion = N'Resultado corregido por error de transcripción.', @es_correccion = 1, @resultado_id = @res OUTPUT;
EXEC laboratorio.sp_validar_publicar_resultado @resultado_id = @res_corr, @validado_por = 2;
GO

/* =====================================================================
   7. MÉDICO TRATANTE: observaciones, tratamientos y seguimientos
   ===================================================================== */
DECLARE @res INT, @medico INT, @pac INT, @sol INT, @obs INT, @tra INT, @n INT = 0, @texto NVARCHAR(2000),
        @diag NVARCHAR(300), @cie VARCHAR(10), @ind NVARCHAR(MAX);

DECLARE cur_res CURSOR LOCAL FAST_FORWARD FOR
    SELECT DISTINCT r.id, s.medico_solicitante_id, s.paciente_id, s.id
    FROM laboratorio.resultados r
    JOIN laboratorio.solicitud_detalle d   ON d.id = r.detalle_id
    JOIN laboratorio.solicitudes_examen s  ON s.id = d.solicitud_id
    WHERE r.estado IN ('PUBLICADO','CORREGIDO')
      AND EXISTS (SELECT 1 FROM laboratorio.resultado_valores v WHERE v.resultado_id = r.id AND v.fuera_rango = 1);
OPEN cur_res;
FETCH NEXT FROM cur_res INTO @res, @medico, @pac, @sol;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @texto = N'Se revisan resultados con valores alterados. Se indica tratamiento y control en 30 días.';
    EXEC clinica.sp_registrar_observacion @resultado_id = @res, @medico_id = @medico, @observacion = @texto,
         @observacion_id = @obs OUTPUT;

    -- Un tratamiento por paciente (los primeros 8 pacientes con valores alterados)
    IF @n < 8 AND NOT EXISTS (SELECT 1 FROM clinica.tratamientos WHERE paciente_id = @pac)
    BEGIN
        SELECT @diag = v.diag, @cie = v.cie, @ind = v.ind
        FROM (VALUES
            (0, N'Diabetes mellitus tipo 2 no controlada', 'E11.9',
                N'[{"medicamento":"Metformina","dosis":"850 mg","frecuencia":"Cada 12 horas","duracion_dias":90,"via":"ORAL","indicaciones":"Tomar con alimentos"}]'),
            (1, N'Hipercolesterolemia', 'E78.0',
                N'[{"medicamento":"Atorvastatina","dosis":"20 mg","frecuencia":"Cada noche","duracion_dias":90,"via":"ORAL","indicaciones":"Dieta baja en grasas"}]'),
            (2, N'Infección de vías urinarias', 'N39.0',
                N'[{"medicamento":"Nitrofurantoína","dosis":"100 mg","frecuencia":"Cada 6 horas","duracion_dias":7,"via":"ORAL","indicaciones":"Abundantes líquidos"},{"medicamento":"Paracetamol","dosis":"500 mg","frecuencia":"Cada 8 horas si hay dolor","duracion_dias":3,"via":"ORAL","indicaciones":null}]'),
            (3, N'Hipotiroidismo subclínico', 'E03.9',
                N'[{"medicamento":"Levotiroxina","dosis":"50 mcg","frecuencia":"Cada mañana en ayunas","duracion_dias":60,"via":"ORAL","indicaciones":"30 minutos antes del desayuno"}]'),
            (4, N'Anemia ferropénica', 'D50.9',
                N'[{"medicamento":"Sulfato ferroso","dosis":"300 mg","frecuencia":"Cada 24 horas","duracion_dias":60,"via":"ORAL","indicaciones":"Con jugo de naranja"}]')
        ) v(k, diag, cie, ind)
        WHERE v.k = @n % 5;

        EXEC clinica.sp_registrar_tratamiento @paciente_id = @pac, @medico_id = @medico, @diagnostico = @diag,
             @solicitud_id = @sol, @cie10 = @cie, @descripcion = N'Tratamiento basado en resultados de laboratorio.',
             @indicaciones_json = @ind, @tratamiento_id = @tra OUTPUT;

        EXEC clinica.sp_registrar_seguimiento @tratamiento_id = @tra, @medico_id = @medico,
             @nota = N'Paciente refiere buena tolerancia al tratamiento.', @evolucion = 'ESTABLE';
        IF @n % 3 = 0
            EXEC clinica.sp_registrar_seguimiento @tratamiento_id = @tra, @medico_id = @medico,
                 @nota = N'Control con valores normalizados. Se da de alta.', @evolucion = 'ALTA';
        SET @n += 1;
    END

    FETCH NEXT FROM cur_res INTO @res, @medico, @pac, @sol;
END
CLOSE cur_res; DEALLOCATE cur_res;
GO

/* =====================================================================
   8. REPORTES PDF, ACCESOS Y LOGS DE EJEMPLO
   ===================================================================== */
INSERT INTO laboratorio.reportes_pdf (tipo, resultado_id, solicitud_id, generado_por, accion, ruta_archivo)
SELECT TOP (10) 'RESULTADO', r.id, d.solicitud_id, p.usuario_id, 'DESCARGADO',
       CONCAT(N'reportes/resultados/', r.id, N'.pdf')
FROM laboratorio.resultados r
JOIN laboratorio.solicitud_detalle d  ON d.id = r.detalle_id
JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id
JOIN clinica.pacientes p              ON p.id = s.paciente_id
WHERE r.estado IN ('PUBLICADO','CORREGIDO') AND p.usuario_id IS NOT NULL
ORDER BY r.id;

EXEC seguridad.sp_registrar_acceso @email = N'paciente01@correo.test', @exito = 1, @ip = '10.0.0.10', @user_agent = N'seed';
EXEC seguridad.sp_registrar_acceso @email = N'paciente02@correo.test', @exito = 0, @ip = '10.0.0.11', @user_agent = N'seed', @motivo = N'Contraseña incorrecta';
EXEC seguridad.sp_registrar_acceso @email = N'admin@bioandes.test',    @exito = 1, @ip = '10.0.0.12', @user_agent = N'seed';
EXEC seguridad.sp_registrar_acceso @email = N'noexiste@correo.test',   @exito = 0, @ip = '10.0.0.13', @user_agent = N'seed', @motivo = N'Usuario inexistente';

EXEC auditoria.sp_registrar_log @nivel = 'INFO', @origen = 'seed_script', @mensaje = N'Carga de datos de prueba completada';
GO

/* =====================================================================
   9. AJUSTES FINALES
   ===================================================================== */
-- Recalcular cupos ocupados (las citas históricas se insertaron sin SP)
UPDATE f
SET ocupados = x.cnt,
    estado   = CASE WHEN f.estado = 'BLOQUEADA' THEN f.estado
                    WHEN x.cnt >= f.capacidad THEN 'LLENA' ELSE 'DISPONIBLE' END
FROM agenda.franjas_horarias f
CROSS APPLY (SELECT COUNT(*) AS cnt FROM agenda.citas c WHERE c.franja_id = f.id AND c.estado <> 'CANCELADA') x
WHERE f.ocupados <> x.cnt;

-- Las notificaciones de la carga semilla tienen correos .test (no entregables).
-- Se marcan como FALLIDA para que el worker de Resend no intente enviarlas.
-- Para la demostración real, registre un paciente con un correo real desde el portal.
UPDATE notificaciones.notificaciones
SET estado = 'FALLIDA', ultimo_error = N'Dato semilla: dominio .test no entregable (no enviado)'
WHERE estado = 'PENDIENTE' AND email_destino LIKE N'%.test';

EXEC sys.sp_set_session_context @key = N'usuario_id', @value = NULL;
EXEC sys.sp_set_session_context @key = N'instancia',  @value = NULL;
GO

/* Resumen de la carga */
SELECT 'usuarios' AS tabla, COUNT(*) AS filas FROM seguridad.usuarios
UNION ALL SELECT 'pacientes',            COUNT(*) FROM clinica.pacientes
UNION ALL SELECT 'medicos',              COUNT(*) FROM clinica.medicos
UNION ALL SELECT 'laboratoristas',       COUNT(*) FROM clinica.laboratoristas
UNION ALL SELECT 'tipos_examen',         COUNT(*) FROM laboratorio.tipos_examen
UNION ALL SELECT 'parametros_examen',    COUNT(*) FROM laboratorio.parametros_examen
UNION ALL SELECT 'franjas_horarias',     COUNT(*) FROM agenda.franjas_horarias
UNION ALL SELECT 'citas',                COUNT(*) FROM agenda.citas
UNION ALL SELECT 'solicitudes_examen',   COUNT(*) FROM laboratorio.solicitudes_examen
UNION ALL SELECT 'solicitud_detalle',    COUNT(*) FROM laboratorio.solicitud_detalle
UNION ALL SELECT 'pagos',                COUNT(*) FROM pagos.pagos
UNION ALL SELECT 'pago_eventos',         COUNT(*) FROM pagos.pago_eventos
UNION ALL SELECT 'resultados',           COUNT(*) FROM laboratorio.resultados
UNION ALL SELECT 'resultado_valores',    COUNT(*) FROM laboratorio.resultado_valores
UNION ALL SELECT 'observaciones',        COUNT(*) FROM clinica.observaciones_medicas
UNION ALL SELECT 'tratamientos',         COUNT(*) FROM clinica.tratamientos
UNION ALL SELECT 'notificaciones',       COUNT(*) FROM notificaciones.notificaciones
UNION ALL SELECT 'auditoria_cambios',    COUNT(*) FROM auditoria.auditoria_cambios
UNION ALL SELECT 'sync_outbox',          COUNT(*) FROM replicacion.sync_outbox;
GO

PRINT 'Script 06 completado: datos de prueba cargados.';
GO
