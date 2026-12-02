-- =====================================================================
-- SUPABASE (PostgreSQL 15+) – BASE DE CONTINGENCIA (solo lectura para las APIs)
-- Script 01: esquema, tablas réplica desnormalizadas y función de aplicación
--            idempotente de eventos provenientes del outbox de Azure SQL.
--
-- Ejecutar en: Supabase > SQL Editor (como postgres).
--
-- Modelo: las tablas réplica NO son normalizadas: guardan la información ya
-- "unida" que se necesita para responder las consultas permitidas cuando
-- Azure SQL no está disponible (resultados, citas, tratamientos, catálogo).
--
-- Consistencia: cada fila guarda version_origen (ROWVERSION de Azure SQL).
-- Un evento solo se aplica si su versión es >= a la almacenada, por lo que
-- reintentos o eventos fuera de orden no sobrescriben datos más nuevos.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS contingencia;
SET search_path = contingencia, public;

-- Conversión de fechas de Azure SQL (UTC sin zona) a timestamptz
CREATE OR REPLACE FUNCTION contingencia.ts_utc(p TEXT)
RETURNS TIMESTAMPTZ LANGUAGE sql STABLE SET search_path = '' AS
$$ SELECT CASE WHEN p IS NULL OR p = '' THEN NULL ELSE (p::timestamp AT TIME ZONE 'UTC') END $$;

-- ---------------------------------------------------------------------
-- Tablas réplica
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS contingencia.info_laboratorio_r (
    id_origen        INTEGER PRIMARY KEY,
    version_origen   BIGINT       NOT NULL,
    nombre           TEXT         NOT NULL,
    ruc              VARCHAR(13)  NOT NULL,
    direccion        TEXT         NOT NULL,
    telefono         VARCHAR(30),
    email            TEXT,
    horario_texto    TEXT,
    descripcion      TEXT,
    sitio_web        TEXT,
    updated_at       TIMESTAMPTZ,
    outbox_id        BIGINT       NOT NULL,
    sincronizado_en  TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS contingencia.tipos_examen_r (
    id_origen            INTEGER PRIMARY KEY,
    version_origen       BIGINT        NOT NULL,
    codigo               VARCHAR(20)   NOT NULL UNIQUE,
    nombre               TEXT          NOT NULL,
    categoria            TEXT          NOT NULL,
    descripcion          TEXT,
    precio               NUMERIC(10,2) NOT NULL CHECK (precio >= 0),
    tipo_muestra         TEXT          NOT NULL,
    requiere_ayuno       BOOLEAN       NOT NULL,
    preparacion          TEXT,
    tiempo_entrega_horas INTEGER       NOT NULL,
    activo               BOOLEAN       NOT NULL,
    parametros           JSONB         NOT NULL DEFAULT '[]'::jsonb,
    outbox_id            BIGINT        NOT NULL,
    sincronizado_en      TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS contingencia.pacientes_r (
    id_origen         INTEGER PRIMARY KEY,
    version_origen    BIGINT       NOT NULL,
    usuario_id        INTEGER,
    cedula            VARCHAR(13)  NOT NULL UNIQUE,
    nombres           TEXT         NOT NULL,
    apellidos         TEXT         NOT NULL,
    fecha_nacimiento  DATE         NOT NULL,
    sexo              CHAR(1)      NOT NULL CHECK (sexo IN ('M','F','O')),
    telefono          VARCHAR(15),
    email             TEXT,
    tipo_sangre       VARCHAR(3),
    alergias          TEXT,
    activo            BOOLEAN      NOT NULL,
    created_at        TIMESTAMPTZ,
    updated_at        TIMESTAMPTZ,
    outbox_id         BIGINT       NOT NULL,
    sincronizado_en   TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS contingencia.citas_r (
    id_origen          INTEGER PRIMARY KEY,
    version_origen     BIGINT       NOT NULL,
    codigo             VARCHAR(20)  NOT NULL UNIQUE,
    paciente_id        INTEGER      NOT NULL,
    paciente_cedula    VARCHAR(13)  NOT NULL,
    paciente_nombre    TEXT         NOT NULL,
    fecha              DATE         NOT NULL,
    hora_inicio        TIME         NOT NULL,
    hora_fin           TIME         NOT NULL,
    estado             VARCHAR(12)  NOT NULL,
    motivo             TEXT,
    canal              VARCHAR(15),
    cancelada_en       TIMESTAMPTZ,
    motivo_cancelacion TEXT,
    created_at         TIMESTAMPTZ,
    updated_at         TIMESTAMPTZ,
    outbox_id          BIGINT       NOT NULL,
    sincronizado_en    TIMESTAMPTZ  NOT NULL DEFAULT now()
);
ALTER TABLE contingencia.citas_r ADD COLUMN IF NOT EXISTS medico_id INTEGER;
ALTER TABLE contingencia.citas_r ADD COLUMN IF NOT EXISTS medico_nombre TEXT;
ALTER TABLE contingencia.citas_r ADD COLUMN IF NOT EXISTS especialidad TEXT;


CREATE TABLE IF NOT EXISTS contingencia.resultados_r (
    id_origen           INTEGER PRIMARY KEY,
    version_origen      BIGINT       NOT NULL,
    solicitud_id        INTEGER      NOT NULL,
    solicitud_codigo    VARCHAR(20)  NOT NULL,
    paciente_id         INTEGER      NOT NULL,
    paciente_cedula     VARCHAR(13)  NOT NULL,
    paciente_nombre     TEXT         NOT NULL,
    tipo_examen_id      INTEGER      NOT NULL,
    examen_codigo       VARCHAR(20)  NOT NULL,
    examen_nombre       TEXT         NOT NULL,
    categoria           TEXT,
    codigo_muestra      VARCHAR(20),
    fecha_toma_muestra  TIMESTAMPTZ,
    estado              VARCHAR(12)  NOT NULL,
    conclusion          TEXT,
    fecha_resultado     TIMESTAMPTZ,
    fecha_validacion    TIMESTAMPTZ,
    version_resultado   INTEGER      NOT NULL,
    laboratorista       TEXT,
    medico_solicitante  TEXT,
    observaciones       JSONB        NOT NULL DEFAULT '[]'::jsonb,
    outbox_id           BIGINT       NOT NULL,
    sincronizado_en     TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS contingencia.resultado_valores_r (
    resultado_id      INTEGER       NOT NULL REFERENCES contingencia.resultados_r(id_origen) ON DELETE CASCADE,
    parametro_id      INTEGER       NOT NULL,
    parametro         TEXT          NOT NULL,
    unidad            TEXT,
    valor_numerico    NUMERIC(12,4),
    valor_texto       TEXT,
    valor_min         NUMERIC(12,4),
    valor_max         NUMERIC(12,4),
    referencia_texto  TEXT,
    fuera_rango       BOOLEAN       NOT NULL DEFAULT false,
    orden             SMALLINT,
    PRIMARY KEY (resultado_id, parametro_id)
);

CREATE TABLE IF NOT EXISTS contingencia.tratamientos_r (
    id_origen        INTEGER PRIMARY KEY,
    version_origen   BIGINT       NOT NULL,
    paciente_id      INTEGER      NOT NULL,
    paciente_cedula  VARCHAR(13)  NOT NULL,
    paciente_nombre  TEXT         NOT NULL,
    medico_id        INTEGER      NOT NULL,
    medico_nombre    TEXT         NOT NULL,
    especialidad     TEXT,
    solicitud_id     INTEGER,
    diagnostico      TEXT         NOT NULL,
    cie10            VARCHAR(10),
    descripcion      TEXT,
    fecha_inicio     DATE         NOT NULL,
    fecha_fin        DATE,
    estado           VARCHAR(12)  NOT NULL,
    indicaciones     JSONB        NOT NULL DEFAULT '[]'::jsonb,
    seguimientos     JSONB        NOT NULL DEFAULT '[]'::jsonb,
    created_at       TIMESTAMPTZ,
    updated_at       TIMESTAMPTZ,
    outbox_id        BIGINT       NOT NULL,
    sincronizado_en  TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Bitácora de eventos recibidos (evidencia de replicación y deduplicación por outbox_id)
CREATE TABLE IF NOT EXISTS contingencia.sync_log (
    id               BIGSERIAL PRIMARY KEY,
    outbox_id        BIGINT       NOT NULL UNIQUE,
    entidad          VARCHAR(20)  NOT NULL,
    entidad_id       INTEGER      NOT NULL,
    operacion        CHAR(1)      NOT NULL,
    version_origen   BIGINT,
    aplicado         BOOLEAN      NOT NULL,
    motivo           TEXT,
    origen_creado_en TIMESTAMPTZ,              -- created_at del evento en Azure SQL
    recibido_en      TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Índices de las consultas de contingencia
CREATE INDEX IF NOT EXISTS ix_resultados_r_cedula   ON contingencia.resultados_r (paciente_cedula, fecha_resultado DESC);
CREATE INDEX IF NOT EXISTS ix_resultados_r_paciente ON contingencia.resultados_r (paciente_id);
CREATE INDEX IF NOT EXISTS ix_resultados_r_solic    ON contingencia.resultados_r (solicitud_codigo);
CREATE INDEX IF NOT EXISTS ix_citas_r_paciente      ON contingencia.citas_r (paciente_id, fecha);
CREATE INDEX IF NOT EXISTS ix_citas_r_fecha         ON contingencia.citas_r (fecha, hora_inicio);
CREATE INDEX IF NOT EXISTS ix_tratamientos_r_pac    ON contingencia.tratamientos_r (paciente_id, estado);
CREATE INDEX IF NOT EXISTS ix_sync_log_entidad      ON contingencia.sync_log (entidad, entidad_id);
CREATE INDEX IF NOT EXISTS ix_sync_log_recibido     ON contingencia.sync_log (recibido_en);

-- ---------------------------------------------------------------------
-- Función de aplicación de eventos (la llama el worker de sincronización)
--   SELECT contingencia.fn_aplicar_evento(:outbox_id, :entidad, :operacion, :payload::jsonb, :creado_en);
-- Devuelve: 'APLICADO' | 'OBSOLETO' (versión menor) | 'DUPLICADO' (outbox ya procesado)
-- Es idempotente: repetir el mismo outbox_id no produce cambios.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION contingencia.fn_aplicar_evento(
    p_outbox_id  BIGINT,
    p_entidad    TEXT,
    p_operacion  TEXT,
    p_payload    JSONB,
    p_creado_en  TEXT DEFAULT NULL
) RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = contingencia, public
AS $$
DECLARE
    v_id      INTEGER := (p_payload->>'id_origen')::INTEGER;
    v_version BIGINT  := (p_payload->>'version_origen')::BIGINT;
    v_filas   INTEGER := 0;
BEGIN
    IF EXISTS (SELECT 1 FROM sync_log WHERE outbox_id = p_outbox_id) THEN
        RETURN 'DUPLICADO';
    END IF;

    IF p_operacion = 'D' THEN
        EXECUTE format('DELETE FROM contingencia.%I WHERE id_origen = $1',
                       CASE p_entidad WHEN 'PACIENTE' THEN 'pacientes_r' WHEN 'CITA' THEN 'citas_r'
                                      WHEN 'RESULTADO' THEN 'resultados_r' WHEN 'TRATAMIENTO' THEN 'tratamientos_r'
                                      WHEN 'TIPO_EXAMEN' THEN 'tipos_examen_r' WHEN 'INFO_LAB' THEN 'info_laboratorio_r' END)
        USING v_id;
        GET DIAGNOSTICS v_filas = ROW_COUNT;

    ELSIF p_entidad = 'PACIENTE' THEN
        INSERT INTO pacientes_r AS t (id_origen, version_origen, usuario_id, cedula, nombres, apellidos, fecha_nacimiento,
                                      sexo, telefono, email, tipo_sangre, alergias, activo, created_at, updated_at, outbox_id, sincronizado_en)
        VALUES (v_id, v_version, (p_payload->>'usuario_id')::INTEGER, p_payload->>'cedula', p_payload->>'nombres',
                p_payload->>'apellidos', (p_payload->>'fecha_nacimiento')::DATE, p_payload->>'sexo', p_payload->>'telefono',
                p_payload->>'email', p_payload->>'tipo_sangre', p_payload->>'alergias', (p_payload->>'activo')::BOOLEAN,
                ts_utc(p_payload->>'created_at'), ts_utc(p_payload->>'updated_at'), p_outbox_id, now())
        ON CONFLICT (id_origen) DO UPDATE SET
            version_origen = EXCLUDED.version_origen, usuario_id = EXCLUDED.usuario_id, cedula = EXCLUDED.cedula,
            nombres = EXCLUDED.nombres, apellidos = EXCLUDED.apellidos, fecha_nacimiento = EXCLUDED.fecha_nacimiento,
            sexo = EXCLUDED.sexo, telefono = EXCLUDED.telefono, email = EXCLUDED.email, tipo_sangre = EXCLUDED.tipo_sangre,
            alergias = EXCLUDED.alergias, activo = EXCLUDED.activo, updated_at = EXCLUDED.updated_at,
            outbox_id = EXCLUDED.outbox_id, sincronizado_en = now()
        WHERE EXCLUDED.version_origen >= t.version_origen;
        GET DIAGNOSTICS v_filas = ROW_COUNT;

    ELSIF p_entidad = 'CITA' THEN
        INSERT INTO citas_r AS t (id_origen, version_origen, codigo, paciente_id, paciente_cedula, paciente_nombre, fecha,
                                  hora_inicio, hora_fin, estado, motivo, canal, cancelada_en, motivo_cancelacion,
                                  created_at, updated_at, outbox_id, sincronizado_en, medico_id, medico_nombre, especialidad)
        VALUES (v_id, v_version, p_payload->>'codigo', (p_payload->>'paciente_id')::INTEGER, p_payload->>'paciente_cedula',
                p_payload->>'paciente_nombre', (p_payload->>'fecha')::DATE, (p_payload->>'hora_inicio')::TIME,
                (p_payload->>'hora_fin')::TIME, p_payload->>'estado', p_payload->>'motivo', p_payload->>'canal',
                ts_utc(p_payload->>'cancelada_en'), p_payload->>'motivo_cancelacion',
                ts_utc(p_payload->>'created_at'), ts_utc(p_payload->>'updated_at'), p_outbox_id, now(), (p_payload->>'medico_id')::INTEGER, p_payload->>'medico_nombre', p_payload->>'especialidad')
        ON CONFLICT (id_origen) DO UPDATE SET
            medico_id=EXCLUDED.medico_id, medico_nombre=EXCLUDED.medico_nombre, especialidad=EXCLUDED.especialidad,
            version_origen = EXCLUDED.version_origen, fecha = EXCLUDED.fecha, hora_inicio = EXCLUDED.hora_inicio,
            hora_fin = EXCLUDED.hora_fin, estado = EXCLUDED.estado, motivo = EXCLUDED.motivo, canal = EXCLUDED.canal,
            cancelada_en = EXCLUDED.cancelada_en, motivo_cancelacion = EXCLUDED.motivo_cancelacion,
            paciente_nombre = EXCLUDED.paciente_nombre, updated_at = EXCLUDED.updated_at,
            outbox_id = EXCLUDED.outbox_id, sincronizado_en = now()
        WHERE EXCLUDED.version_origen >= t.version_origen;
        GET DIAGNOSTICS v_filas = ROW_COUNT;

    ELSIF p_entidad = 'TIPO_EXAMEN' THEN
        INSERT INTO tipos_examen_r AS t (id_origen, version_origen, codigo, nombre, categoria, descripcion, precio, tipo_muestra,
                                         requiere_ayuno, preparacion, tiempo_entrega_horas, activo, parametros, outbox_id, sincronizado_en)
        VALUES (v_id, v_version, p_payload->>'codigo', p_payload->>'nombre', p_payload->>'categoria', p_payload->>'descripcion',
                (p_payload->>'precio')::NUMERIC, p_payload->>'tipo_muestra', (p_payload->>'requiere_ayuno')::BOOLEAN,
                p_payload->>'preparacion', (p_payload->>'tiempo_entrega_horas')::INTEGER, (p_payload->>'activo')::BOOLEAN,
                COALESCE(p_payload->'parametros', '[]'::jsonb), p_outbox_id, now())
        ON CONFLICT (id_origen) DO UPDATE SET
            version_origen = EXCLUDED.version_origen, codigo = EXCLUDED.codigo, nombre = EXCLUDED.nombre,
            categoria = EXCLUDED.categoria, descripcion = EXCLUDED.descripcion, precio = EXCLUDED.precio,
            tipo_muestra = EXCLUDED.tipo_muestra, requiere_ayuno = EXCLUDED.requiere_ayuno, preparacion = EXCLUDED.preparacion,
            tiempo_entrega_horas = EXCLUDED.tiempo_entrega_horas, activo = EXCLUDED.activo, parametros = EXCLUDED.parametros,
            outbox_id = EXCLUDED.outbox_id, sincronizado_en = now()
        WHERE EXCLUDED.version_origen >= t.version_origen;
        GET DIAGNOSTICS v_filas = ROW_COUNT;

    ELSIF p_entidad = 'INFO_LAB' THEN
        INSERT INTO info_laboratorio_r AS t (id_origen, version_origen, nombre, ruc, direccion, telefono, email, horario_texto,
                                             descripcion, sitio_web, updated_at, outbox_id, sincronizado_en)
        VALUES (v_id, v_version, p_payload->>'nombre', p_payload->>'ruc', p_payload->>'direccion', p_payload->>'telefono',
                p_payload->>'email', p_payload->>'horario_texto', p_payload->>'descripcion', p_payload->>'sitio_web',
                ts_utc(p_payload->>'updated_at'), p_outbox_id, now())
        ON CONFLICT (id_origen) DO UPDATE SET
            version_origen = EXCLUDED.version_origen, nombre = EXCLUDED.nombre, ruc = EXCLUDED.ruc, direccion = EXCLUDED.direccion,
            telefono = EXCLUDED.telefono, email = EXCLUDED.email, horario_texto = EXCLUDED.horario_texto,
            descripcion = EXCLUDED.descripcion, sitio_web = EXCLUDED.sitio_web, updated_at = EXCLUDED.updated_at,
            outbox_id = EXCLUDED.outbox_id, sincronizado_en = now()
        WHERE EXCLUDED.version_origen >= t.version_origen;
        GET DIAGNOSTICS v_filas = ROW_COUNT;

    ELSIF p_entidad = 'RESULTADO' THEN
        INSERT INTO resultados_r AS t (id_origen, version_origen, solicitud_id, solicitud_codigo, paciente_id, paciente_cedula,
                                       paciente_nombre, tipo_examen_id, examen_codigo, examen_nombre, categoria, codigo_muestra,
                                       fecha_toma_muestra, estado, conclusion, fecha_resultado, fecha_validacion, version_resultado,
                                       laboratorista, medico_solicitante, observaciones, outbox_id, sincronizado_en)
        VALUES (v_id, v_version, (p_payload->>'solicitud_id')::INTEGER, p_payload->>'solicitud_codigo',
                (p_payload->>'paciente_id')::INTEGER, p_payload->>'paciente_cedula', p_payload->>'paciente_nombre',
                (p_payload->>'tipo_examen_id')::INTEGER, p_payload->>'examen_codigo', p_payload->>'examen_nombre',
                p_payload->>'categoria', p_payload->>'codigo_muestra', ts_utc(p_payload->>'fecha_toma_muestra'),
                p_payload->>'estado', p_payload->>'conclusion', ts_utc(p_payload->>'fecha_resultado'),
                ts_utc(p_payload->>'fecha_validacion'), (p_payload->>'version')::INTEGER,
                p_payload->>'laboratorista', p_payload->>'medico_solicitante',
                COALESCE(p_payload->'observaciones', '[]'::jsonb), p_outbox_id, now())
        ON CONFLICT (id_origen) DO UPDATE SET
            version_origen = EXCLUDED.version_origen, estado = EXCLUDED.estado, conclusion = EXCLUDED.conclusion,
            fecha_resultado = EXCLUDED.fecha_resultado, fecha_validacion = EXCLUDED.fecha_validacion,
            version_resultado = EXCLUDED.version_resultado, laboratorista = EXCLUDED.laboratorista,
            observaciones = EXCLUDED.observaciones, codigo_muestra = EXCLUDED.codigo_muestra,
            fecha_toma_muestra = EXCLUDED.fecha_toma_muestra, paciente_nombre = EXCLUDED.paciente_nombre,
            outbox_id = EXCLUDED.outbox_id, sincronizado_en = now()
        WHERE EXCLUDED.version_origen >= t.version_origen;
        GET DIAGNOSTICS v_filas = ROW_COUNT;

        -- Los valores se reemplazan completos solo si la cabecera se aplicó
        IF v_filas > 0 THEN
            DELETE FROM resultado_valores_r WHERE resultado_id = v_id;
            INSERT INTO resultado_valores_r (resultado_id, parametro_id, parametro, unidad, valor_numerico, valor_texto,
                                             valor_min, valor_max, referencia_texto, fuera_rango, orden)
            SELECT v_id, (v->>'parametro_id')::INTEGER, v->>'parametro', v->>'unidad',
                   (v->>'valor_numerico')::NUMERIC, v->>'valor_texto', (v->>'valor_min')::NUMERIC,
                   (v->>'valor_max')::NUMERIC, v->>'referencia_texto', COALESCE((v->>'fuera_rango')::BOOLEAN, false),
                   (v->>'orden')::SMALLINT
            FROM jsonb_array_elements(COALESCE(p_payload->'valores', '[]'::jsonb)) AS v;
        END IF;

    ELSIF p_entidad = 'TRATAMIENTO' THEN
        INSERT INTO tratamientos_r AS t (id_origen, version_origen, paciente_id, paciente_cedula, paciente_nombre, medico_id,
                                         medico_nombre, especialidad, solicitud_id, diagnostico, cie10, descripcion,
                                         fecha_inicio, fecha_fin, estado, indicaciones, seguimientos, created_at, updated_at,
                                         outbox_id, sincronizado_en)
        VALUES (v_id, v_version, (p_payload->>'paciente_id')::INTEGER, p_payload->>'paciente_cedula',
                p_payload->>'paciente_nombre', (p_payload->>'medico_id')::INTEGER, p_payload->>'medico_nombre',
                p_payload->>'especialidad', (p_payload->>'solicitud_id')::INTEGER, p_payload->>'diagnostico',
                p_payload->>'cie10', p_payload->>'descripcion', (p_payload->>'fecha_inicio')::DATE,
                (p_payload->>'fecha_fin')::DATE, p_payload->>'estado',
                COALESCE(p_payload->'indicaciones', '[]'::jsonb), COALESCE(p_payload->'seguimientos', '[]'::jsonb),
                ts_utc(p_payload->>'created_at'), ts_utc(p_payload->>'updated_at'), p_outbox_id, now())
        ON CONFLICT (id_origen) DO UPDATE SET
            version_origen = EXCLUDED.version_origen, diagnostico = EXCLUDED.diagnostico, cie10 = EXCLUDED.cie10,
            descripcion = EXCLUDED.descripcion, fecha_inicio = EXCLUDED.fecha_inicio, fecha_fin = EXCLUDED.fecha_fin,
            estado = EXCLUDED.estado, indicaciones = EXCLUDED.indicaciones, seguimientos = EXCLUDED.seguimientos,
            updated_at = EXCLUDED.updated_at, outbox_id = EXCLUDED.outbox_id, sincronizado_en = now()
        WHERE EXCLUDED.version_origen >= t.version_origen;
        GET DIAGNOSTICS v_filas = ROW_COUNT;

    ELSE
        -- PAGO / SOLICITUD no forman parte de la contingencia (Azure los marca NO_APLICA)
        INSERT INTO sync_log (outbox_id, entidad, entidad_id, operacion, version_origen, aplicado, motivo, origen_creado_en)
        VALUES (p_outbox_id, p_entidad, COALESCE(v_id, 0), p_operacion, v_version, false, 'Entidad no replicada en contingencia',
                ts_utc(p_creado_en));
        RETURN 'IGNORADO';
    END IF;

    INSERT INTO sync_log (outbox_id, entidad, entidad_id, operacion, version_origen, aplicado, motivo, origen_creado_en)
    VALUES (p_outbox_id, p_entidad, v_id, p_operacion, v_version, v_filas > 0,
            CASE WHEN v_filas > 0 THEN NULL ELSE 'Versión obsoleta: ya existe una versión más reciente' END,
            ts_utc(p_creado_en));

    RETURN CASE WHEN v_filas > 0 THEN 'APLICADO' ELSE 'OBSOLETO' END;
END;
$$;

-- ---------------------------------------------------------------------
-- Vistas de contingencia (consultas permitidas en modo solo lectura)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW contingencia.vw_resultados_paciente AS
SELECT r.paciente_id, r.paciente_cedula, r.paciente_nombre, r.solicitud_codigo, r.id_origen AS resultado_id,
       r.examen_codigo, r.examen_nombre, r.categoria, r.estado, r.version_resultado, r.fecha_resultado,
       r.fecha_validacion, r.conclusion, r.laboratorista,
       v.parametro, v.unidad, v.valor_numerico, v.valor_texto, v.valor_min, v.valor_max,
       v.referencia_texto, v.fuera_rango, v.orden, r.sincronizado_en
FROM contingencia.resultados_r r
JOIN contingencia.resultado_valores_r v ON v.resultado_id = r.id_origen
WHERE r.estado IN ('PUBLICADO','CORREGIDO');

CREATE OR REPLACE VIEW contingencia.vw_citas_proximas AS
SELECT id_origen AS cita_id, codigo, paciente_id, paciente_cedula, paciente_nombre, fecha, hora_inicio, hora_fin,
       estado, motivo, sincronizado_en
FROM contingencia.citas_r
WHERE fecha >= (now() AT TIME ZONE 'America/Guayaquil')::date
  AND estado IN ('RESERVADA','CONFIRMADA');

CREATE OR REPLACE VIEW contingencia.vw_tratamientos_activos AS
SELECT id_origen AS tratamiento_id, paciente_id, paciente_cedula, paciente_nombre, medico_nombre, especialidad,
       diagnostico, cie10, fecha_inicio, fecha_fin, indicaciones, seguimientos, sincronizado_en
FROM contingencia.tratamientos_r
WHERE estado = 'ACTIVO';

-- Estado de la réplica (para comparar con replicacion.vw_estado_replicacion de Azure)
CREATE OR REPLACE VIEW contingencia.vw_estado_sync AS
SELECT 'PACIENTE' AS entidad, COUNT(*) AS registros, MAX(version_origen) AS max_version, MAX(sincronizado_en) AS ultima_sync FROM contingencia.pacientes_r
UNION ALL SELECT 'CITA',        COUNT(*), MAX(version_origen), MAX(sincronizado_en) FROM contingencia.citas_r
UNION ALL SELECT 'RESULTADO',   COUNT(*), MAX(version_origen), MAX(sincronizado_en) FROM contingencia.resultados_r
UNION ALL SELECT 'TRATAMIENTO', COUNT(*), MAX(version_origen), MAX(sincronizado_en) FROM contingencia.tratamientos_r
UNION ALL SELECT 'TIPO_EXAMEN', COUNT(*), MAX(version_origen), MAX(sincronizado_en) FROM contingencia.tipos_examen_r
UNION ALL SELECT 'INFO_LAB',    COUNT(*), MAX(version_origen), MAX(sincronizado_en) FROM contingencia.info_laboratorio_r;

-- Funciones de consulta usadas por las APIs en modo contingencia
CREATE OR REPLACE FUNCTION contingencia.fn_resultados_por_paciente(p_paciente_id INTEGER)
RETURNS TABLE (resultado_id INTEGER, solicitud_codigo VARCHAR, examen_nombre TEXT, estado VARCHAR,
               fecha_resultado TIMESTAMPTZ, conclusion TEXT, valores JSONB, observaciones JSONB)
LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT r.id_origen, r.solicitud_codigo, r.examen_nombre, r.estado, r.fecha_resultado, r.conclusion,
           COALESCE((SELECT jsonb_agg(to_jsonb(v) - 'resultado_id' ORDER BY v.orden)
                     FROM contingencia.resultado_valores_r v WHERE v.resultado_id = r.id_origen), '[]'::jsonb),
           r.observaciones
    FROM contingencia.resultados_r r
    WHERE r.paciente_id = p_paciente_id AND r.estado IN ('PUBLICADO','CORREGIDO')
    ORDER BY r.fecha_resultado DESC;
$$;

CREATE OR REPLACE FUNCTION contingencia.fn_resultados_por_cedula(p_cedula VARCHAR)
RETURNS TABLE (resultado_id INTEGER, solicitud_codigo VARCHAR, examen_nombre TEXT, estado VARCHAR,
               fecha_resultado TIMESTAMPTZ, conclusion TEXT, valores JSONB, observaciones JSONB)
LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT f.*
    FROM (SELECT DISTINCT r.paciente_id FROM contingencia.resultados_r r WHERE r.paciente_cedula = p_cedula) p
    CROSS JOIN LATERAL contingencia.fn_resultados_por_paciente(p.paciente_id) f;
$$;
