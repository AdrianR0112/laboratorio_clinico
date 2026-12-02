-- Ejecutar antes de Azure 15 y de reiniciar la API/worker. Reejecutable.

ALTER TABLE contingencia.citas_r ADD COLUMN IF NOT EXISTS medico_id INTEGER;
ALTER TABLE contingencia.citas_r ADD COLUMN IF NOT EXISTS medico_nombre TEXT;
ALTER TABLE contingencia.citas_r ADD COLUMN IF NOT EXISTS especialidad TEXT;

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
