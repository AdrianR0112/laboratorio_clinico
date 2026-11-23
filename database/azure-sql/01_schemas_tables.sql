/* =====================================================================
   PLATAFORMA DISTRIBUIDA - LABORATORIO CLÍNICO
   Script 01: Esquemas, secuencias, tablas y restricciones de integridad
   Motor: Azure SQL Database (compatible con SQL Server 2019+)
   Ejecutar conectado a la base de datos del proyecto (Azure SQL no admite USE).
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------
   1. ESQUEMAS (uno por servicio lógico de la arquitectura SOA)
   --------------------------------------------------------------------- */
IF SCHEMA_ID(N'seguridad')      IS NULL EXEC(N'CREATE SCHEMA seguridad');
IF SCHEMA_ID(N'clinica')        IS NULL EXEC(N'CREATE SCHEMA clinica');
IF SCHEMA_ID(N'laboratorio')    IS NULL EXEC(N'CREATE SCHEMA laboratorio');
IF SCHEMA_ID(N'agenda')         IS NULL EXEC(N'CREATE SCHEMA agenda');
IF SCHEMA_ID(N'pagos')          IS NULL EXEC(N'CREATE SCHEMA pagos');
IF SCHEMA_ID(N'notificaciones') IS NULL EXEC(N'CREATE SCHEMA notificaciones');
IF SCHEMA_ID(N'auditoria')      IS NULL EXEC(N'CREATE SCHEMA auditoria');
IF SCHEMA_ID(N'replicacion')    IS NULL EXEC(N'CREATE SCHEMA replicacion');
GO

/* ---------------------------------------------------------------------
   2. SECUENCIAS (códigos legibles de negocio)
   --------------------------------------------------------------------- */
CREATE SEQUENCE agenda.seq_cita            AS BIGINT START WITH 1 INCREMENT BY 1;
CREATE SEQUENCE laboratorio.seq_solicitud  AS BIGINT START WITH 1 INCREMENT BY 1;
CREATE SEQUENCE laboratorio.seq_muestra    AS BIGINT START WITH 1 INCREMENT BY 1;
CREATE SEQUENCE pagos.seq_pago             AS BIGINT START WITH 1 INCREMENT BY 1;
GO

/* =====================================================================
   3. ESQUEMA SEGURIDAD: usuarios, roles, permisos, tokens
   ===================================================================== */
CREATE TABLE seguridad.roles (
    id              INT IDENTITY(1,1) NOT NULL,
    codigo          VARCHAR(30)    NOT NULL,
    nombre          NVARCHAR(80)   NOT NULL,
    descripcion     NVARCHAR(250)  NULL,
    activo          BIT            NOT NULL CONSTRAINT df_roles_activo DEFAULT (1),
    created_at      DATETIME2(0)   NOT NULL CONSTRAINT df_roles_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_roles PRIMARY KEY (id),
    CONSTRAINT uq_roles_codigo UNIQUE (codigo),
    CONSTRAINT ck_roles_codigo CHECK (codigo IN ('PACIENTE','LABORATORISTA','MEDICO','ADMIN'))
);

CREATE TABLE seguridad.permisos (
    id              INT IDENTITY(1,1) NOT NULL,
    codigo          VARCHAR(60)    NOT NULL,   -- p.ej. citas:crear
    modulo          VARCHAR(40)    NOT NULL,
    descripcion     NVARCHAR(250)  NULL,
    CONSTRAINT pk_permisos PRIMARY KEY (id),
    CONSTRAINT uq_permisos_codigo UNIQUE (codigo)
);

CREATE TABLE seguridad.rol_permisos (
    rol_id          INT NOT NULL,
    permiso_id      INT NOT NULL,
    CONSTRAINT pk_rol_permisos PRIMARY KEY (rol_id, permiso_id),
    CONSTRAINT fk_rolperm_rol     FOREIGN KEY (rol_id)     REFERENCES seguridad.roles(id),
    CONSTRAINT fk_rolperm_permiso FOREIGN KEY (permiso_id) REFERENCES seguridad.permisos(id)
);

CREATE TABLE seguridad.usuarios (
    id                  INT IDENTITY(1,1) NOT NULL,
    email               NVARCHAR(150)  NOT NULL,
    password_hash       NVARCHAR(255)  NOT NULL,  -- hash werkzeug/bcrypt, nunca texto plano
    activo              BIT            NOT NULL CONSTRAINT df_usuarios_activo DEFAULT (1),
    email_verificado    BIT            NOT NULL CONSTRAINT df_usuarios_verif DEFAULT (0),
    intentos_fallidos   TINYINT        NOT NULL CONSTRAINT df_usuarios_intentos DEFAULT (0),
    bloqueado_hasta     DATETIME2(0)   NULL,
    ultimo_acceso       DATETIME2(0)   NULL,
    created_at          DATETIME2(0)   NOT NULL CONSTRAINT df_usuarios_created DEFAULT (SYSUTCDATETIME()),
    updated_at          DATETIME2(0)   NOT NULL CONSTRAINT df_usuarios_updated DEFAULT (SYSUTCDATETIME()),
    row_ver             ROWVERSION     NOT NULL,
    CONSTRAINT pk_usuarios PRIMARY KEY (id),
    CONSTRAINT uq_usuarios_email UNIQUE (email),
    CONSTRAINT ck_usuarios_email CHECK (email LIKE '%_@_%._%'),
    CONSTRAINT ck_usuarios_hash  CHECK (LEN(password_hash) >= 20)
);

CREATE TABLE seguridad.usuario_roles (
    usuario_id      INT NOT NULL,
    rol_id          INT NOT NULL,
    asignado_en     DATETIME2(0) NOT NULL CONSTRAINT df_usrrol_fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_usuario_roles PRIMARY KEY (usuario_id, rol_id),
    CONSTRAINT fk_usrrol_usuario FOREIGN KEY (usuario_id) REFERENCES seguridad.usuarios(id),
    CONSTRAINT fk_usrrol_rol     FOREIGN KEY (rol_id)     REFERENCES seguridad.roles(id)
);

CREATE TABLE seguridad.refresh_tokens (
    id              BIGINT IDENTITY(1,1) NOT NULL,
    usuario_id      INT            NOT NULL,
    jti             VARCHAR(64)    NOT NULL,   -- identificador único del JWT
    expira_en       DATETIME2(0)   NOT NULL,
    revocado        BIT            NOT NULL CONSTRAINT df_rt_revocado DEFAULT (0),
    revocado_en     DATETIME2(0)   NULL,
    ip              VARCHAR(45)    NULL,
    user_agent      NVARCHAR(300)  NULL,
    created_at      DATETIME2(0)   NOT NULL CONSTRAINT df_rt_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_refresh_tokens PRIMARY KEY (id),
    CONSTRAINT uq_refresh_tokens_jti UNIQUE (jti),
    CONSTRAINT fk_rt_usuario FOREIGN KEY (usuario_id) REFERENCES seguridad.usuarios(id),
    CONSTRAINT ck_rt_expira CHECK (expira_en > created_at)
);
GO

/* =====================================================================
   4. ESQUEMA CLINICA: pacientes, personal, tratamientos
   ===================================================================== */
CREATE TABLE clinica.especialidades (
    id              INT IDENTITY(1,1) NOT NULL,
    nombre          NVARCHAR(100) NOT NULL,
    descripcion     NVARCHAR(250) NULL,
    CONSTRAINT pk_especialidades PRIMARY KEY (id),
    CONSTRAINT uq_especialidades_nombre UNIQUE (nombre)
);

CREATE TABLE clinica.pacientes (
    id                  INT IDENTITY(1,1) NOT NULL,
    usuario_id          INT            NULL,       -- NULL: paciente registrado en ventanilla sin cuenta
    cedula              VARCHAR(13)    NOT NULL,
    nombres             NVARCHAR(100)  NOT NULL,
    apellidos           NVARCHAR(100)  NOT NULL,
    fecha_nacimiento    DATE           NOT NULL,
    sexo                CHAR(1)        NOT NULL,
    telefono            VARCHAR(15)    NULL,
    email               NVARCHAR(150)  NULL,
    direccion           NVARCHAR(250)  NULL,
    tipo_sangre         VARCHAR(3)     NULL,
    alergias            NVARCHAR(500)  NULL,
    contacto_emergencia NVARCHAR(150)  NULL,
    activo              BIT            NOT NULL CONSTRAINT df_pac_activo DEFAULT (1),
    created_at          DATETIME2(0)   NOT NULL CONSTRAINT df_pac_created DEFAULT (SYSUTCDATETIME()),
    updated_at          DATETIME2(0)   NOT NULL CONSTRAINT df_pac_updated DEFAULT (SYSUTCDATETIME()),
    row_ver             ROWVERSION     NOT NULL,
    CONSTRAINT pk_pacientes PRIMARY KEY (id),
    CONSTRAINT uq_pacientes_cedula UNIQUE (cedula),
    CONSTRAINT fk_pac_usuario FOREIGN KEY (usuario_id) REFERENCES seguridad.usuarios(id),
    CONSTRAINT ck_pac_cedula  CHECK (LEN(cedula) BETWEEN 10 AND 13 AND cedula NOT LIKE '%[^0-9]%'),
    CONSTRAINT ck_pac_fnac    CHECK (fecha_nacimiento > '1900-01-01' AND fecha_nacimiento <= CAST(GETDATE() AS DATE)),
    CONSTRAINT ck_pac_sexo    CHECK (sexo IN ('M','F','O')),
    CONSTRAINT ck_pac_sangre  CHECK (tipo_sangre IS NULL OR tipo_sangre IN ('A+','A-','B+','B-','AB+','AB-','O+','O-')),
    CONSTRAINT ck_pac_email   CHECK (email IS NULL OR email LIKE '%_@_%._%')
);

CREATE TABLE clinica.medicos (
    id                    INT IDENTITY(1,1) NOT NULL,
    usuario_id            INT            NOT NULL,
    cedula                VARCHAR(13)    NOT NULL,
    nombres               NVARCHAR(100)  NOT NULL,
    apellidos             NVARCHAR(100)  NOT NULL,
    especialidad_id       INT            NOT NULL,
    registro_profesional  VARCHAR(30)    NOT NULL,
    telefono              VARCHAR(15)    NULL,
    activo                BIT            NOT NULL CONSTRAINT df_med_activo DEFAULT (1),
    created_at            DATETIME2(0)   NOT NULL CONSTRAINT df_med_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_medicos PRIMARY KEY (id),
    CONSTRAINT uq_medicos_usuario  UNIQUE (usuario_id),
    CONSTRAINT uq_medicos_cedula   UNIQUE (cedula),
    CONSTRAINT uq_medicos_registro UNIQUE (registro_profesional),
    CONSTRAINT fk_med_usuario      FOREIGN KEY (usuario_id)      REFERENCES seguridad.usuarios(id),
    CONSTRAINT fk_med_especialidad FOREIGN KEY (especialidad_id) REFERENCES clinica.especialidades(id),
    CONSTRAINT ck_med_cedula CHECK (LEN(cedula) BETWEEN 10 AND 13 AND cedula NOT LIKE '%[^0-9]%')
);

CREATE TABLE clinica.laboratoristas (
    id                    INT IDENTITY(1,1) NOT NULL,
    usuario_id            INT            NOT NULL,
    cedula                VARCHAR(13)    NOT NULL,
    nombres               NVARCHAR(100)  NOT NULL,
    apellidos             NVARCHAR(100)  NOT NULL,
    registro_profesional  VARCHAR(30)    NOT NULL,
    area                  NVARCHAR(80)   NULL,     -- Hematología, Bioquímica, ...
    telefono              VARCHAR(15)    NULL,
    activo                BIT            NOT NULL CONSTRAINT df_lab_activo DEFAULT (1),
    created_at            DATETIME2(0)   NOT NULL CONSTRAINT df_lab_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_laboratoristas PRIMARY KEY (id),
    CONSTRAINT uq_laboratoristas_usuario  UNIQUE (usuario_id),
    CONSTRAINT uq_laboratoristas_cedula   UNIQUE (cedula),
    CONSTRAINT uq_laboratoristas_registro UNIQUE (registro_profesional),
    CONSTRAINT fk_labo_usuario FOREIGN KEY (usuario_id) REFERENCES seguridad.usuarios(id),
    CONSTRAINT ck_labo_cedula CHECK (LEN(cedula) BETWEEN 10 AND 13 AND cedula NOT LIKE '%[^0-9]%')
);
GO

/* =====================================================================
   5. ESQUEMA LABORATORIO: catálogo de exámenes
   ===================================================================== */
CREATE TABLE laboratorio.info_laboratorio (
    id              INT IDENTITY(1,1) NOT NULL,
    nombre          NVARCHAR(150) NOT NULL,
    ruc             VARCHAR(13)   NOT NULL,
    direccion       NVARCHAR(250) NOT NULL,
    telefono        VARCHAR(30)   NULL,
    email           NVARCHAR(150) NULL,
    horario_texto   NVARCHAR(250) NULL,
    descripcion     NVARCHAR(1000) NULL,
    sitio_web       NVARCHAR(200) NULL,
    updated_at      DATETIME2(0)  NOT NULL CONSTRAINT df_info_updated DEFAULT (SYSUTCDATETIME()),
    row_ver         ROWVERSION    NOT NULL,
    CONSTRAINT pk_info_laboratorio PRIMARY KEY (id),
    CONSTRAINT uq_info_ruc UNIQUE (ruc)
);

CREATE TABLE laboratorio.categorias_examen (
    id              INT IDENTITY(1,1) NOT NULL,
    nombre          NVARCHAR(100) NOT NULL,
    descripcion     NVARCHAR(250) NULL,
    CONSTRAINT pk_categorias_examen PRIMARY KEY (id),
    CONSTRAINT uq_categorias_nombre UNIQUE (nombre)
);

CREATE TABLE laboratorio.tipos_examen (
    id                    INT IDENTITY(1,1) NOT NULL,
    codigo                VARCHAR(20)    NOT NULL,
    nombre                NVARCHAR(150)  NOT NULL,
    categoria_id          INT            NOT NULL,
    descripcion           NVARCHAR(500)  NULL,
    precio                DECIMAL(10,2)  NOT NULL,
    tipo_muestra          NVARCHAR(50)   NOT NULL,   -- Sangre, Orina, Heces, Hisopado...
    requiere_ayuno        BIT            NOT NULL CONSTRAINT df_tex_ayuno DEFAULT (0),
    preparacion           NVARCHAR(500)  NULL,
    tiempo_entrega_horas  INT            NOT NULL CONSTRAINT df_tex_tiempo DEFAULT (24),
    activo                BIT            NOT NULL CONSTRAINT df_tex_activo DEFAULT (1),
    created_at            DATETIME2(0)   NOT NULL CONSTRAINT df_tex_created DEFAULT (SYSUTCDATETIME()),
    updated_at            DATETIME2(0)   NOT NULL CONSTRAINT df_tex_updated DEFAULT (SYSUTCDATETIME()),
    row_ver               ROWVERSION     NOT NULL,
    CONSTRAINT pk_tipos_examen PRIMARY KEY (id),
    CONSTRAINT uq_tipos_examen_codigo UNIQUE (codigo),
    CONSTRAINT fk_tex_categoria FOREIGN KEY (categoria_id) REFERENCES laboratorio.categorias_examen(id),
    CONSTRAINT ck_tex_precio CHECK (precio >= 0),
    CONSTRAINT ck_tex_tiempo CHECK (tiempo_entrega_horas BETWEEN 1 AND 720)
);

CREATE TABLE laboratorio.parametros_examen (
    id                INT IDENTITY(1,1) NOT NULL,
    tipo_examen_id    INT            NOT NULL,
    nombre            NVARCHAR(100)  NOT NULL,
    unidad            NVARCHAR(30)   NULL,
    valor_min         DECIMAL(12,4)  NULL,
    valor_max         DECIMAL(12,4)  NULL,
    referencia_texto  NVARCHAR(150)  NULL,     -- para parámetros cualitativos (p.ej. "Negativo")
    orden             SMALLINT       NOT NULL CONSTRAINT df_par_orden DEFAULT (1),
    CONSTRAINT pk_parametros_examen PRIMARY KEY (id),
    CONSTRAINT uq_parametros_tipo_nombre UNIQUE (tipo_examen_id, nombre),
    CONSTRAINT fk_par_tipo FOREIGN KEY (tipo_examen_id) REFERENCES laboratorio.tipos_examen(id),
    CONSTRAINT ck_par_rango CHECK (valor_min IS NULL OR valor_max IS NULL OR valor_min <= valor_max),
    CONSTRAINT ck_par_ref   CHECK (valor_min IS NOT NULL OR valor_max IS NOT NULL OR referencia_texto IS NOT NULL)
);
GO

/* =====================================================================
   6. ESQUEMA AGENDA: horarios, franjas y citas
   ===================================================================== */
CREATE TABLE agenda.horarios_atencion (
    id                  INT IDENTITY(1,1) NOT NULL,
    dia_semana          TINYINT  NOT NULL,   -- 1 = lunes ... 7 = domingo
    hora_inicio         TIME(0)  NOT NULL,
    hora_fin            TIME(0)  NOT NULL,
    duracion_slot_min   SMALLINT NOT NULL CONSTRAINT df_hor_dur DEFAULT (30),
    capacidad_por_slot  SMALLINT NOT NULL CONSTRAINT df_hor_cap DEFAULT (3),
    activo              BIT      NOT NULL CONSTRAINT df_hor_activo DEFAULT (1),
    CONSTRAINT pk_horarios_atencion PRIMARY KEY (id),
    CONSTRAINT uq_horarios_dia_inicio UNIQUE (dia_semana, hora_inicio),
    CONSTRAINT ck_hor_dia  CHECK (dia_semana BETWEEN 1 AND 7),
    CONSTRAINT ck_hor_rango CHECK (hora_fin > hora_inicio),
    CONSTRAINT ck_hor_dur  CHECK (duracion_slot_min BETWEEN 5 AND 240),
    CONSTRAINT ck_hor_cap  CHECK (capacidad_por_slot BETWEEN 1 AND 50)
);

CREATE TABLE agenda.franjas_horarias (
    id              INT IDENTITY(1,1) NOT NULL,
    fecha           DATE         NOT NULL,
    hora_inicio     TIME(0)      NOT NULL,
    hora_fin        TIME(0)      NOT NULL,
    capacidad       SMALLINT     NOT NULL,
    ocupados        SMALLINT     NOT NULL CONSTRAINT df_fra_ocupados DEFAULT (0),
    estado          VARCHAR(12)  NOT NULL CONSTRAINT df_fra_estado DEFAULT ('DISPONIBLE'),
    created_at      DATETIME2(0) NOT NULL CONSTRAINT df_fra_created DEFAULT (SYSUTCDATETIME()),
    updated_at      DATETIME2(0) NOT NULL CONSTRAINT df_fra_updated DEFAULT (SYSUTCDATETIME()),
    row_ver         ROWVERSION   NOT NULL,
    CONSTRAINT pk_franjas_horarias PRIMARY KEY (id),
    CONSTRAINT uq_franjas_fecha_hora UNIQUE (fecha, hora_inicio),
    CONSTRAINT ck_fra_rango     CHECK (hora_fin > hora_inicio),
    CONSTRAINT ck_fra_capacidad CHECK (capacidad > 0),
    -- Barrera final de integridad contra sobreventa de cupos (concurrencia)
    CONSTRAINT ck_fra_ocupados  CHECK (ocupados >= 0 AND ocupados <= capacidad),
    CONSTRAINT ck_fra_estado    CHECK (estado IN ('DISPONIBLE','LLENA','BLOQUEADA'))
);

CREATE TABLE agenda.citas (
    id                  INT IDENTITY(1,1) NOT NULL,
    codigo              VARCHAR(20)    NOT NULL,
    paciente_id         INT            NOT NULL,
    franja_id           INT            NOT NULL,
    estado              VARCHAR(12)    NOT NULL CONSTRAINT df_cit_estado DEFAULT ('RESERVADA'),
    motivo              NVARCHAR(300)  NULL,
    canal               VARCHAR(15)    NOT NULL CONSTRAINT df_cit_canal DEFAULT ('WEB_FLUTTER'),
    cancelada_en        DATETIME2(0)   NULL,
    motivo_cancelacion  NVARCHAR(300)  NULL,
    created_at          DATETIME2(0)   NOT NULL CONSTRAINT df_cit_created DEFAULT (SYSUTCDATETIME()),
    updated_at          DATETIME2(0)   NOT NULL CONSTRAINT df_cit_updated DEFAULT (SYSUTCDATETIME()),
    row_ver             ROWVERSION     NOT NULL,
    CONSTRAINT pk_citas PRIMARY KEY (id),
    CONSTRAINT uq_citas_codigo UNIQUE (codigo),
    CONSTRAINT fk_cit_paciente FOREIGN KEY (paciente_id) REFERENCES clinica.pacientes(id),
    CONSTRAINT fk_cit_franja   FOREIGN KEY (franja_id)   REFERENCES agenda.franjas_horarias(id),
    CONSTRAINT ck_cit_estado   CHECK (estado IN ('RESERVADA','CONFIRMADA','ATENDIDA','CANCELADA','NO_ASISTIO')),
    CONSTRAINT ck_cit_canal    CHECK (canal IN ('WEB_FLUTTER','ANGULAR','VENTANILLA','SOAP')),
    CONSTRAINT ck_cit_cancel   CHECK ((estado = 'CANCELADA' AND cancelada_en IS NOT NULL)
                                   OR (estado <> 'CANCELADA' AND cancelada_en IS NULL))
);
GO

/* =====================================================================
   7. ESQUEMA LABORATORIO: solicitudes, muestras y resultados
   ===================================================================== */
CREATE TABLE laboratorio.solicitudes_examen (
    id                      INT IDENTITY(1,1) NOT NULL,
    codigo                  VARCHAR(20)    NOT NULL,
    paciente_id             INT            NOT NULL,
    medico_solicitante_id   INT            NULL,
    cita_id                 INT            NULL,
    estado                  VARCHAR(15)    NOT NULL CONSTRAINT df_sol_estado DEFAULT ('PENDIENTE_PAGO'),
    prioridad               VARCHAR(8)     NOT NULL CONSTRAINT df_sol_prioridad DEFAULT ('NORMAL'),
    subtotal                DECIMAL(10,2)  NOT NULL CONSTRAINT df_sol_subtotal DEFAULT (0),
    descuento               DECIMAL(10,2)  NOT NULL CONSTRAINT df_sol_descuento DEFAULT (0),
    total                   DECIMAL(10,2)  NOT NULL CONSTRAINT df_sol_total DEFAULT (0),
    observaciones           NVARCHAR(500)  NULL,
    created_at              DATETIME2(0)   NOT NULL CONSTRAINT df_sol_created DEFAULT (SYSUTCDATETIME()),
    updated_at              DATETIME2(0)   NOT NULL CONSTRAINT df_sol_updated DEFAULT (SYSUTCDATETIME()),
    row_ver                 ROWVERSION     NOT NULL,
    CONSTRAINT pk_solicitudes_examen PRIMARY KEY (id),
    CONSTRAINT uq_solicitudes_codigo UNIQUE (codigo),
    CONSTRAINT fk_sol_paciente FOREIGN KEY (paciente_id)           REFERENCES clinica.pacientes(id),
    CONSTRAINT fk_sol_medico   FOREIGN KEY (medico_solicitante_id) REFERENCES clinica.medicos(id),
    CONSTRAINT fk_sol_cita     FOREIGN KEY (cita_id)               REFERENCES agenda.citas(id),
    CONSTRAINT ck_sol_estado   CHECK (estado IN ('PENDIENTE_PAGO','PAGADA','EN_PROCESO','COMPLETADA','ANULADA')),
    CONSTRAINT ck_sol_prioridad CHECK (prioridad IN ('NORMAL','URGENTE')),
    CONSTRAINT ck_sol_montos   CHECK (subtotal >= 0 AND descuento >= 0 AND descuento <= subtotal
                                      AND total = subtotal - descuento)
);

CREATE TABLE laboratorio.solicitud_detalle (
    id                  INT IDENTITY(1,1) NOT NULL,
    solicitud_id        INT            NOT NULL,
    tipo_examen_id      INT            NOT NULL,
    precio_unitario     DECIMAL(10,2)  NOT NULL,   -- precio congelado al momento de la solicitud
    estado              VARCHAR(15)    NOT NULL CONSTRAINT df_det_estado DEFAULT ('PENDIENTE'),
    codigo_muestra      VARCHAR(20)    NULL,
    fecha_toma_muestra  DATETIME2(0)   NULL,
    laboratorista_id    INT            NULL,
    created_at          DATETIME2(0)   NOT NULL CONSTRAINT df_det_created DEFAULT (SYSUTCDATETIME()),
    updated_at          DATETIME2(0)   NOT NULL CONSTRAINT df_det_updated DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_solicitud_detalle PRIMARY KEY (id),
    CONSTRAINT uq_detalle_solicitud_tipo UNIQUE (solicitud_id, tipo_examen_id),
    CONSTRAINT fk_det_solicitud     FOREIGN KEY (solicitud_id)     REFERENCES laboratorio.solicitudes_examen(id),
    CONSTRAINT fk_det_tipo          FOREIGN KEY (tipo_examen_id)   REFERENCES laboratorio.tipos_examen(id),
    CONSTRAINT fk_det_laboratorista FOREIGN KEY (laboratorista_id) REFERENCES clinica.laboratoristas(id),
    CONSTRAINT ck_det_precio CHECK (precio_unitario >= 0),
    CONSTRAINT ck_det_estado CHECK (estado IN ('PENDIENTE','MUESTRA_TOMADA','EN_ANALISIS','COMPLETADO','ANULADO')),
    CONSTRAINT ck_det_muestra CHECK (estado IN ('PENDIENTE','ANULADO')
                                     OR (codigo_muestra IS NOT NULL AND fecha_toma_muestra IS NOT NULL))
);

CREATE TABLE laboratorio.resultados (
    id                  INT IDENTITY(1,1) NOT NULL,
    detalle_id          INT            NOT NULL,
    laboratorista_id    INT            NOT NULL,
    estado              VARCHAR(12)    NOT NULL CONSTRAINT df_res_estado DEFAULT ('BORRADOR'),
    conclusion          NVARCHAR(1000) NULL,
    fecha_resultado     DATETIME2(0)   NOT NULL CONSTRAINT df_res_fecha DEFAULT (SYSUTCDATETIME()),
    validado_por        INT            NULL,
    fecha_validacion    DATETIME2(0)   NULL,
    version             INT            NOT NULL CONSTRAINT df_res_version DEFAULT (1),
    created_at          DATETIME2(0)   NOT NULL CONSTRAINT df_res_created DEFAULT (SYSUTCDATETIME()),
    updated_at          DATETIME2(0)   NOT NULL CONSTRAINT df_res_updated DEFAULT (SYSUTCDATETIME()),
    row_ver             ROWVERSION     NOT NULL,
    CONSTRAINT pk_resultados PRIMARY KEY (id),
    CONSTRAINT uq_resultados_detalle UNIQUE (detalle_id),          -- 1 resultado por examen solicitado
    CONSTRAINT fk_res_detalle       FOREIGN KEY (detalle_id)       REFERENCES laboratorio.solicitud_detalle(id),
    CONSTRAINT fk_res_laboratorista FOREIGN KEY (laboratorista_id) REFERENCES clinica.laboratoristas(id),
    CONSTRAINT fk_res_validador     FOREIGN KEY (validado_por)     REFERENCES clinica.laboratoristas(id),
    CONSTRAINT ck_res_estado  CHECK (estado IN ('BORRADOR','VALIDADO','PUBLICADO','CORREGIDO')),
    CONSTRAINT ck_res_version CHECK (version >= 1),
    CONSTRAINT ck_res_validacion CHECK (estado = 'BORRADOR' OR (validado_por IS NOT NULL AND fecha_validacion IS NOT NULL))
);

CREATE TABLE laboratorio.resultado_valores (
    id                INT IDENTITY(1,1) NOT NULL,
    resultado_id      INT            NOT NULL,
    parametro_id      INT            NOT NULL,
    valor_numerico    DECIMAL(12,4)  NULL,
    valor_texto       NVARCHAR(200)  NULL,
    fuera_rango       BIT            NOT NULL CONSTRAINT df_rv_fuera DEFAULT (0),
    CONSTRAINT pk_resultado_valores PRIMARY KEY (id),
    CONSTRAINT uq_rv_resultado_parametro UNIQUE (resultado_id, parametro_id),
    CONSTRAINT fk_rv_resultado FOREIGN KEY (resultado_id) REFERENCES laboratorio.resultados(id) ON DELETE CASCADE,
    CONSTRAINT fk_rv_parametro FOREIGN KEY (parametro_id) REFERENCES laboratorio.parametros_examen(id),
    CONSTRAINT ck_rv_valor CHECK (valor_numerico IS NOT NULL OR valor_texto IS NOT NULL)
);

CREATE TABLE laboratorio.reportes_pdf (
    id                BIGINT IDENTITY(1,1) NOT NULL,
    tipo              VARCHAR(20)    NOT NULL,   -- RESULTADO, SOLICITUD, TRATAMIENTO, ADMINISTRATIVO
    solicitud_id      INT            NULL,
    resultado_id      INT            NULL,
    generado_por      INT            NOT NULL,   -- usuario que generó/descargó
    accion            VARCHAR(10)    NOT NULL CONSTRAINT df_rep_accion DEFAULT ('GENERADO'),
    ruta_archivo      NVARCHAR(400)  NULL,       -- ruta Blob/disco (si se almacena)
    hash_sha256       CHAR(64)       NULL,
    created_at        DATETIME2(0)   NOT NULL CONSTRAINT df_rep_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_reportes_pdf PRIMARY KEY (id),
    CONSTRAINT fk_rep_solicitud FOREIGN KEY (solicitud_id) REFERENCES laboratorio.solicitudes_examen(id),
    CONSTRAINT fk_rep_resultado FOREIGN KEY (resultado_id) REFERENCES laboratorio.resultados(id),
    CONSTRAINT fk_rep_usuario   FOREIGN KEY (generado_por) REFERENCES seguridad.usuarios(id),
    CONSTRAINT ck_rep_tipo   CHECK (tipo IN ('RESULTADO','SOLICITUD','TRATAMIENTO','ADMINISTRATIVO')),
    CONSTRAINT ck_rep_accion CHECK (accion IN ('GENERADO','DESCARGADO')),
    CONSTRAINT ck_rep_ref    CHECK (tipo = 'ADMINISTRATIVO' OR solicitud_id IS NOT NULL OR resultado_id IS NOT NULL)
);
GO

/* =====================================================================
   8. ESQUEMA CLINICA: observaciones y tratamientos del médico tratante
   ===================================================================== */
CREATE TABLE clinica.observaciones_medicas (
    id              INT IDENTITY(1,1) NOT NULL,
    resultado_id    INT             NOT NULL,
    medico_id       INT             NOT NULL,
    observacion     NVARCHAR(2000)  NOT NULL,
    created_at      DATETIME2(0)    NOT NULL CONSTRAINT df_obs_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_observaciones_medicas PRIMARY KEY (id),
    CONSTRAINT fk_obs_resultado FOREIGN KEY (resultado_id) REFERENCES laboratorio.resultados(id),
    CONSTRAINT fk_obs_medico    FOREIGN KEY (medico_id)    REFERENCES clinica.medicos(id),
    CONSTRAINT ck_obs_texto     CHECK (LEN(observacion) >= 3)
);

CREATE TABLE clinica.tratamientos (
    id              INT IDENTITY(1,1) NOT NULL,
    paciente_id     INT            NOT NULL,
    medico_id       INT            NOT NULL,
    solicitud_id    INT            NULL,     -- exámenes que originaron el tratamiento
    diagnostico     NVARCHAR(300)  NOT NULL,
    cie10           VARCHAR(10)    NULL,
    descripcion     NVARCHAR(2000) NULL,
    fecha_inicio    DATE           NOT NULL,
    fecha_fin       DATE           NULL,
    estado          VARCHAR(12)    NOT NULL CONSTRAINT df_tra_estado DEFAULT ('ACTIVO'),
    created_at      DATETIME2(0)   NOT NULL CONSTRAINT df_tra_created DEFAULT (SYSUTCDATETIME()),
    updated_at      DATETIME2(0)   NOT NULL CONSTRAINT df_tra_updated DEFAULT (SYSUTCDATETIME()),
    row_ver         ROWVERSION     NOT NULL,
    CONSTRAINT pk_tratamientos PRIMARY KEY (id),
    CONSTRAINT fk_tra_paciente  FOREIGN KEY (paciente_id)  REFERENCES clinica.pacientes(id),
    CONSTRAINT fk_tra_medico    FOREIGN KEY (medico_id)    REFERENCES clinica.medicos(id),
    CONSTRAINT fk_tra_solicitud FOREIGN KEY (solicitud_id) REFERENCES laboratorio.solicitudes_examen(id),
    CONSTRAINT ck_tra_fechas CHECK (fecha_fin IS NULL OR fecha_fin >= fecha_inicio),
    CONSTRAINT ck_tra_estado CHECK (estado IN ('ACTIVO','FINALIZADO','SUSPENDIDO'))
);

CREATE TABLE clinica.tratamiento_indicaciones (
    id              INT IDENTITY(1,1) NOT NULL,
    tratamiento_id  INT            NOT NULL,
    medicamento     NVARCHAR(150)  NOT NULL,
    dosis           NVARCHAR(60)   NOT NULL,
    frecuencia      NVARCHAR(60)   NOT NULL,
    duracion_dias   SMALLINT       NULL,
    via             VARCHAR(20)    NOT NULL CONSTRAINT df_ind_via DEFAULT ('ORAL'),
    indicaciones    NVARCHAR(500)  NULL,
    CONSTRAINT pk_tratamiento_indicaciones PRIMARY KEY (id),
    CONSTRAINT fk_ind_tratamiento FOREIGN KEY (tratamiento_id) REFERENCES clinica.tratamientos(id) ON DELETE CASCADE,
    CONSTRAINT ck_ind_duracion CHECK (duracion_dias IS NULL OR duracion_dias BETWEEN 1 AND 365),
    CONSTRAINT ck_ind_via CHECK (via IN ('ORAL','INTRAVENOSA','INTRAMUSCULAR','SUBCUTANEA','TOPICA','INHALATORIA','OTRA'))
);

CREATE TABLE clinica.seguimientos_tratamiento (
    id              INT IDENTITY(1,1) NOT NULL,
    tratamiento_id  INT            NOT NULL,
    medico_id       INT            NOT NULL,
    fecha           DATETIME2(0)   NOT NULL CONSTRAINT df_seg_fecha DEFAULT (SYSUTCDATETIME()),
    nota            NVARCHAR(2000) NOT NULL,
    evolucion       VARCHAR(12)    NOT NULL,
    CONSTRAINT pk_seguimientos_tratamiento PRIMARY KEY (id),
    CONSTRAINT fk_seg_tratamiento FOREIGN KEY (tratamiento_id) REFERENCES clinica.tratamientos(id),
    CONSTRAINT fk_seg_medico      FOREIGN KEY (medico_id)      REFERENCES clinica.medicos(id),
    CONSTRAINT ck_seg_evolucion CHECK (evolucion IN ('MEJORA','ESTABLE','EMPEORA','ALTA'))
);
GO

/* =====================================================================
   9. ESQUEMA PAGOS: métodos, pagos (sandbox) y eventos/webhooks
   ===================================================================== */
CREATE TABLE pagos.metodos_pago (
    id              INT IDENTITY(1,1) NOT NULL,
    codigo          VARCHAR(20)   NOT NULL,
    nombre          NVARCHAR(80)  NOT NULL,
    es_pasarela     BIT           NOT NULL,   -- 1 = Stripe/PayPal/MercadoPago (sandbox), 0 = simulado
    activo          BIT           NOT NULL CONSTRAINT df_met_activo DEFAULT (1),
    CONSTRAINT pk_metodos_pago PRIMARY KEY (id),
    CONSTRAINT uq_metodos_codigo UNIQUE (codigo),
    CONSTRAINT ck_met_codigo CHECK (codigo IN ('STRIPE_TEST','PAYPAL_SANDBOX','MERCADOPAGO_TEST','TRANSFERENCIA','QR','EFECTIVO'))
);

CREATE TABLE pagos.pagos (
    id                  INT IDENTITY(1,1) NOT NULL,
    codigo              VARCHAR(20)    NOT NULL,
    solicitud_id        INT            NOT NULL,
    paciente_id         INT            NOT NULL,
    metodo_id           INT            NOT NULL,
    monto               DECIMAL(10,2)  NOT NULL,
    moneda              CHAR(3)        NOT NULL CONSTRAINT df_pag_moneda DEFAULT ('USD'),
    estado              VARCHAR(12)    NOT NULL CONSTRAINT df_pag_estado DEFAULT ('PENDIENTE'),
    idempotency_key     VARCHAR(64)    NOT NULL,   -- evita pagos duplicados por reintentos del cliente
    referencia_externa  VARCHAR(120)   NULL,       -- id de sesión/orden de Stripe/PayPal/MP
    url_checkout        NVARCHAR(500)  NULL,
    motivo_rechazo      NVARCHAR(300)  NULL,
    fecha_expiracion    DATETIME2(0)   NOT NULL,
    fecha_confirmacion  DATETIME2(0)   NULL,
    created_at          DATETIME2(0)   NOT NULL CONSTRAINT df_pag_created DEFAULT (SYSUTCDATETIME()),
    updated_at          DATETIME2(0)   NOT NULL CONSTRAINT df_pag_updated DEFAULT (SYSUTCDATETIME()),
    row_ver             ROWVERSION     NOT NULL,
    CONSTRAINT pk_pagos PRIMARY KEY (id),
    CONSTRAINT uq_pagos_codigo UNIQUE (codigo),
    CONSTRAINT uq_pagos_idempotency UNIQUE (idempotency_key),
    CONSTRAINT fk_pag_solicitud FOREIGN KEY (solicitud_id) REFERENCES laboratorio.solicitudes_examen(id),
    CONSTRAINT fk_pag_paciente  FOREIGN KEY (paciente_id)  REFERENCES clinica.pacientes(id),
    CONSTRAINT fk_pag_metodo    FOREIGN KEY (metodo_id)    REFERENCES pagos.metodos_pago(id),
    CONSTRAINT ck_pag_monto  CHECK (monto > 0),
    CONSTRAINT ck_pag_moneda CHECK (moneda IN ('USD')),
    CONSTRAINT ck_pag_estado CHECK (estado IN ('PENDIENTE','PROCESANDO','APROBADO','RECHAZADO','EXPIRADO','REEMBOLSADO')),
    CONSTRAINT ck_pag_confirmacion CHECK (estado NOT IN ('APROBADO','REEMBOLSADO') OR fecha_confirmacion IS NOT NULL),
    CONSTRAINT ck_pag_rechazo CHECK (estado <> 'RECHAZADO' OR motivo_rechazo IS NOT NULL)
);

CREATE TABLE pagos.pago_eventos (
    id                  BIGINT IDENTITY(1,1) NOT NULL,
    pago_id             INT            NOT NULL,
    estado_anterior     VARCHAR(12)    NULL,
    estado_nuevo        VARCHAR(12)    NOT NULL,
    origen              VARCHAR(10)    NOT NULL,
    evento_externo_id   VARCHAR(120)   NULL,     -- id del webhook (idempotencia)
    payload_json        NVARCHAR(MAX)  NULL,
    created_at          DATETIME2(0)   NOT NULL CONSTRAINT df_pev_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_pago_eventos PRIMARY KEY (id),
    CONSTRAINT fk_pev_pago FOREIGN KEY (pago_id) REFERENCES pagos.pagos(id),
    CONSTRAINT ck_pev_origen CHECK (origen IN ('API','WEBHOOK','POLLING','MANUAL','JOB')),
    CONSTRAINT ck_pev_json   CHECK (payload_json IS NULL OR ISJSON(payload_json) = 1)
);
GO

/* =====================================================================
   10. ESQUEMA NOTIFICACIONES: plantillas y cola de correos (Resend)
   ===================================================================== */
CREATE TABLE notificaciones.plantillas (
    id              INT IDENTITY(1,1) NOT NULL,
    codigo          VARCHAR(40)     NOT NULL,
    asunto          NVARCHAR(200)   NOT NULL,
    cuerpo_html     NVARCHAR(MAX)   NOT NULL,   -- usa variables {{nombre}}, {{codigo}}, ...
    activo          BIT             NOT NULL CONSTRAINT df_pla_activo DEFAULT (1),
    CONSTRAINT pk_plantillas PRIMARY KEY (id),
    CONSTRAINT uq_plantillas_codigo UNIQUE (codigo)
);

CREATE TABLE notificaciones.notificaciones (
    id                    BIGINT IDENTITY(1,1) NOT NULL,
    usuario_id            INT             NULL,
    email_destino         NVARCHAR(150)   NOT NULL,
    plantilla_id          INT             NOT NULL,
    variables_json        NVARCHAR(MAX)   NULL,
    canal                 VARCHAR(10)     NOT NULL CONSTRAINT df_not_canal DEFAULT ('EMAIL'),
    proveedor             VARCHAR(20)     NOT NULL CONSTRAINT df_not_prov DEFAULT ('RESEND'),
    estado                VARCHAR(10)     NOT NULL CONSTRAINT df_not_estado DEFAULT ('PENDIENTE'),
    intentos              TINYINT         NOT NULL CONSTRAINT df_not_intentos DEFAULT (0),
    proveedor_message_id  VARCHAR(150)    NULL,
    ultimo_error          NVARCHAR(1000)  NULL,
    entidad               VARCHAR(20)     NULL,   -- CITA, PAGO, RESULTADO, TRATAMIENTO
    entidad_id            INT             NULL,
    programada_en         DATETIME2(0)    NOT NULL CONSTRAINT df_not_prog DEFAULT (SYSUTCDATETIME()),
    tomada_en             DATETIME2(0)    NULL,
    enviada_en            DATETIME2(0)    NULL,
    created_at            DATETIME2(0)    NOT NULL CONSTRAINT df_not_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_notificaciones PRIMARY KEY (id),
    CONSTRAINT fk_not_usuario   FOREIGN KEY (usuario_id)   REFERENCES seguridad.usuarios(id),
    CONSTRAINT fk_not_plantilla FOREIGN KEY (plantilla_id) REFERENCES notificaciones.plantillas(id),
    CONSTRAINT ck_not_canal  CHECK (canal IN ('EMAIL','SMS','PUSH')),
    CONSTRAINT ck_not_estado CHECK (estado IN ('PENDIENTE','ENVIANDO','ENVIADA','FALLIDA')),
    CONSTRAINT ck_not_json   CHECK (variables_json IS NULL OR ISJSON(variables_json) = 1),
    CONSTRAINT ck_not_enviada CHECK (estado <> 'ENVIADA' OR enviada_en IS NOT NULL)
);
GO

/* =====================================================================
   11. ESQUEMA AUDITORIA: cambios, eventos/errores, accesos, salud
   ===================================================================== */
CREATE TABLE auditoria.auditoria_cambios (
    id                BIGINT IDENTITY(1,1) NOT NULL,
    tabla             VARCHAR(80)     NOT NULL,
    registro_id       INT             NOT NULL,
    accion            CHAR(1)         NOT NULL,   -- I / U / D
    usuario_app       NVARCHAR(100)   NULL,       -- tomado de SESSION_CONTEXT('usuario_id') que fija la API
    instancia_api     VARCHAR(30)     NULL,       -- SESSION_CONTEXT('instancia') (api1..api4)
    usuario_bd        NVARCHAR(128)   NOT NULL CONSTRAINT df_aud_usrbd DEFAULT (SUSER_SNAME()),
    valores_antes     NVARCHAR(MAX)   NULL,
    valores_despues   NVARCHAR(MAX)   NULL,
    created_at        DATETIME2(3)    NOT NULL CONSTRAINT df_aud_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_auditoria_cambios PRIMARY KEY (id),
    CONSTRAINT ck_aud_accion CHECK (accion IN ('I','U','D'))
);

CREATE TABLE auditoria.log_eventos (
    id              BIGINT IDENTITY(1,1) NOT NULL,
    nivel           VARCHAR(8)      NOT NULL,
    origen          VARCHAR(30)     NOT NULL,   -- api1..api4, sync_worker, soap, nginx...
    endpoint        NVARCHAR(200)   NULL,
    metodo_http     VARCHAR(7)      NULL,
    status_code     SMALLINT        NULL,
    duracion_ms     INT             NULL,
    usuario_id      INT             NULL,
    correlation_id  VARCHAR(64)     NULL,
    mensaje         NVARCHAR(1000)  NOT NULL,
    detalle         NVARCHAR(MAX)   NULL,
    created_at      DATETIME2(3)    NOT NULL CONSTRAINT df_log_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_log_eventos PRIMARY KEY (id),
    CONSTRAINT ck_log_nivel CHECK (nivel IN ('DEBUG','INFO','WARNING','ERROR','CRITICAL'))
);

CREATE TABLE auditoria.accesos (
    id              BIGINT IDENTITY(1,1) NOT NULL,
    usuario_id      INT             NULL,
    email           NVARCHAR(150)   NOT NULL,
    exito           BIT             NOT NULL,
    motivo          NVARCHAR(200)   NULL,
    ip              VARCHAR(45)     NULL,
    user_agent      NVARCHAR(300)   NULL,
    created_at      DATETIME2(0)    NOT NULL CONSTRAINT df_acc_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_accesos PRIMARY KEY (id),
    CONSTRAINT fk_acc_usuario FOREIGN KEY (usuario_id) REFERENCES seguridad.usuarios(id)
);

CREATE TABLE auditoria.health_status (
    id              BIGINT IDENTITY(1,1) NOT NULL,
    componente      VARCHAR(30)     NOT NULL,   -- AZURE_SQL, SUPABASE, MONGO, api1..api4, VM1, VM2
    estado          VARCHAR(10)     NOT NULL,
    latencia_ms     INT             NULL,
    detalle         NVARCHAR(500)   NULL,
    reportado_por   VARCHAR(30)     NULL,
    created_at      DATETIME2(3)    NOT NULL CONSTRAINT df_hs_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_health_status PRIMARY KEY (id),
    CONSTRAINT ck_hs_estado CHECK (estado IN ('UP','DEGRADED','DOWN','RECOVERED'))
);
GO

/* =====================================================================
   12. ESQUEMA REPLICACION: outbox transaccional hacia Supabase y MongoDB
   ===================================================================== */
CREATE TABLE replicacion.sync_outbox (
    id                  BIGINT IDENTITY(1,1) NOT NULL,
    entidad             VARCHAR(20)     NOT NULL,
    entidad_id          INT             NOT NULL,
    operacion           CHAR(1)         NOT NULL,   -- I / U / D
    payload             NVARCHAR(MAX)   NOT NULL,   -- documento JSON listo para destino
    version_origen      BIGINT          NULL,       -- ROWVERSION convertido (orden de versiones)
    created_at          DATETIME2(3)    NOT NULL CONSTRAINT df_out_created DEFAULT (SYSUTCDATETIME()),
    -- Estado hacia Supabase (contingencia)
    estado_supabase     VARCHAR(10)     NOT NULL CONSTRAINT df_out_est_sb DEFAULT ('PENDIENTE'),
    intentos_supabase   TINYINT         NOT NULL CONSTRAINT df_out_int_sb DEFAULT (0),
    error_supabase      NVARCHAR(1000)  NULL,
    tomado_supabase_en  DATETIME2(3)    NULL,
    sync_supabase_en    DATETIME2(3)    NULL,
    -- Estado hacia MongoDB Atlas (documental / auditoría)
    estado_mongo        VARCHAR(10)     NOT NULL CONSTRAINT df_out_est_mg DEFAULT ('PENDIENTE'),
    intentos_mongo      TINYINT         NOT NULL CONSTRAINT df_out_int_mg DEFAULT (0),
    error_mongo         NVARCHAR(1000)  NULL,
    tomado_mongo_en     DATETIME2(3)    NULL,
    sync_mongo_en       DATETIME2(3)    NULL,
    CONSTRAINT pk_sync_outbox PRIMARY KEY (id),
    CONSTRAINT ck_out_entidad  CHECK (entidad IN ('PACIENTE','CITA','PAGO','RESULTADO','TRATAMIENTO','TIPO_EXAMEN','INFO_LAB','SOLICITUD')),
    CONSTRAINT ck_out_op       CHECK (operacion IN ('I','U','D')),
    CONSTRAINT ck_out_payload  CHECK (ISJSON(payload) = 1),
    CONSTRAINT ck_out_est_sb   CHECK (estado_supabase IN ('PENDIENTE','PROCESANDO','OK','ERROR','FALLIDO','NO_APLICA')),
    CONSTRAINT ck_out_est_mg   CHECK (estado_mongo    IN ('PENDIENTE','PROCESANDO','OK','ERROR','FALLIDO','NO_APLICA'))
);

CREATE TABLE replicacion.sync_checkpoint (
    destino             VARCHAR(20)   NOT NULL,   -- SUPABASE, MONGO, MONGO_AUDITORIA
    ultimo_id           BIGINT        NOT NULL CONSTRAINT df_chk_ultimo DEFAULT (0),
    ultima_ejecucion    DATETIME2(3)  NULL,
    CONSTRAINT pk_sync_checkpoint PRIMARY KEY (destino),
    CONSTRAINT ck_chk_destino CHECK (destino IN ('SUPABASE','MONGO','MONGO_AUDITORIA'))
);

CREATE TABLE replicacion.sync_ejecuciones (
    id                  BIGINT IDENTITY(1,1) NOT NULL,
    destino             VARCHAR(20)     NOT NULL,
    instancia_worker    VARCHAR(50)     NULL,
    inicio              DATETIME2(3)    NOT NULL,
    fin                 DATETIME2(3)    NULL,
    leidos              INT             NOT NULL CONSTRAINT df_eje_leidos DEFAULT (0),
    exitosos            INT             NOT NULL CONSTRAINT df_eje_ok DEFAULT (0),
    fallidos            INT             NOT NULL CONSTRAINT df_eje_fail DEFAULT (0),
    desde_outbox_id     BIGINT          NULL,
    hasta_outbox_id     BIGINT          NULL,
    estado              VARCHAR(10)     NOT NULL,
    mensaje             NVARCHAR(1000)  NULL,
    CONSTRAINT pk_sync_ejecuciones PRIMARY KEY (id),
    CONSTRAINT ck_eje_destino CHECK (destino IN ('SUPABASE','MONGO','MONGO_AUDITORIA')),
    CONSTRAINT ck_eje_estado  CHECK (estado IN ('OK','PARCIAL','ERROR','SIN_DATOS')),
    CONSTRAINT ck_eje_fechas  CHECK (fin IS NULL OR fin >= inicio),
    CONSTRAINT ck_eje_conteo  CHECK (exitosos + fallidos <= leidos)
);
GO

PRINT 'Script 01 completado: esquemas, secuencias y tablas creados.';
GO
