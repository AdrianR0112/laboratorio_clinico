/* =====================================================================
   Script 04: Triggers
   A) Auditoría: registra antes/después (JSON) de cada cambio relevante.
      La API debe fijar el contexto al abrir la conexión:
         EXEC sp_set_session_context @key=N'usuario_id', @value=<id>;
         EXEC sp_set_session_context @key=N'instancia',  @value=N'api1';
   B) Outbox: cada cambio replicable genera un evento en replicacion.sync_outbox
      DENTRO de la misma transacción (patrón Transactional Outbox). El worker de
      sincronización lo lee de forma incremental y lo envía a Supabase/MongoDB.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   A) TRIGGERS DE AUDITORÍA
   ===================================================================== */

CREATE OR ALTER TRIGGER seguridad.trg_usuarios_auditoria
ON seguridad.usuarios AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    -- Nunca se audita password_hash
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'seguridad.usuarios', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.id, x.email, x.activo, x.email_verificado, x.intentos_fallidos, x.bloqueado_hasta, x.ultimo_acceso,
                   CASE WHEN i.password_hash <> x.password_hash THEN 1 ELSE 0 END AS password_cambiado
              FROM deleted x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.id, x.email, x.activo, x.email_verificado, x.intentos_fallidos, x.bloqueado_hasta, x.ultimo_acceso
              FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER seguridad.trg_usuario_roles_auditoria
ON seguridad.usuario_roles AFTER INSERT, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'seguridad.usuario_roles', i.usuario_id, 'I',
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           NULL, (SELECT i.usuario_id, i.rol_id, r.codigo AS rol FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i JOIN seguridad.roles r ON r.id = i.rol_id
    UNION ALL
    SELECT 'seguridad.usuario_roles', d.usuario_id, 'D',
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT d.usuario_id, d.rol_id, r.codigo AS rol FOR JSON PATH, WITHOUT_ARRAY_WRAPPER), NULL
    FROM deleted d JOIN seguridad.roles r ON r.id = d.rol_id;
END;
GO

CREATE OR ALTER TRIGGER clinica.trg_pacientes_auditoria
ON clinica.pacientes AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'clinica.pacientes', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER agenda.trg_citas_auditoria
ON agenda.citas AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'agenda.citas', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER laboratorio.trg_solicitudes_auditoria
ON laboratorio.solicitudes_examen AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'laboratorio.solicitudes_examen', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER laboratorio.trg_resultados_auditoria
ON laboratorio.resultados AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'laboratorio.resultados', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER laboratorio.trg_resultado_valores_auditoria
ON laboratorio.resultado_valores AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'laboratorio.resultado_valores', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER pagos.trg_pagos_auditoria
ON pagos.pagos AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'pagos.pagos', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER clinica.trg_tratamientos_auditoria
ON clinica.tratamientos AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'clinica.tratamientos', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER laboratorio.trg_tipos_examen_auditoria
ON laboratorio.tipos_examen AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'laboratorio.tipos_examen', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

/* =====================================================================
   B) TRIGGERS DE OUTBOX (replicación incremental)
   estado_supabase = 'NO_APLICA' para entidades que no se requieren en
   la base de contingencia (pagos, solicitudes) pero sí en MongoDB.
   ===================================================================== */

CREATE OR ALTER TRIGGER clinica.trg_pacientes_outbox
ON clinica.pacientes AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'PACIENTE', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_paciente(i.id), CAST(i.row_ver AS BIGINT)
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER agenda.trg_citas_outbox
ON agenda.citas AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'CITA', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_cita(i.id), CAST(i.row_ver AS BIGINT)
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER laboratorio.trg_tipos_examen_outbox
ON laboratorio.tipos_examen AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'TIPO_EXAMEN', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_tipo_examen(i.id), CAST(i.row_ver AS BIGINT)
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;
END;
GO

-- Cambios en parámetros vuelven a publicar el tipo de examen completo
CREATE OR ALTER TRIGGER laboratorio.trg_parametros_outbox
ON laboratorio.parametros_examen AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'TIPO_EXAMEN', t.id, 'U', replicacion.fn_json_tipo_examen(t.id), CAST(t.row_ver AS BIGINT)
    FROM laboratorio.tipos_examen t
    WHERE t.id IN (SELECT tipo_examen_id FROM inserted UNION SELECT tipo_examen_id FROM deleted);
END;
GO

CREATE OR ALTER TRIGGER laboratorio.trg_info_lab_outbox
ON laboratorio.info_laboratorio AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'INFO_LAB', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_info_lab(i.id), CAST(i.row_ver AS BIGINT)
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;
END;
GO

-- Resultados: se replican solo al publicarse/corregirse (o al despublicarse por corrección)
CREATE OR ALTER TRIGGER laboratorio.trg_resultados_outbox
ON laboratorio.resultados AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'RESULTADO', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_resultado(i.id), CAST(i.row_ver AS BIGINT)
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id
    WHERE i.estado IN ('PUBLICADO','CORREGIDO')
       OR d.estado IN ('PUBLICADO','CORREGIDO');
END;
GO

-- Observaciones del médico: actualizan el documento del resultado replicado
CREATE OR ALTER TRIGGER clinica.trg_observaciones_outbox
ON clinica.observaciones_medicas AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'RESULTADO', r.id, 'U', replicacion.fn_json_resultado(r.id), CAST(r.row_ver AS BIGINT)
    FROM laboratorio.resultados r
    WHERE r.id IN (SELECT resultado_id FROM inserted);
END;
GO

CREATE OR ALTER TRIGGER clinica.trg_tratamientos_outbox
ON clinica.tratamientos AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'TRATAMIENTO', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_tratamiento(i.id), CAST(i.row_ver AS BIGINT)
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;
END;
GO

CREATE OR ALTER TRIGGER clinica.trg_indicaciones_outbox
ON clinica.tratamiento_indicaciones AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'TRATAMIENTO', t.id, 'U', replicacion.fn_json_tratamiento(t.id), CAST(t.row_ver AS BIGINT)
    FROM clinica.tratamientos t
    WHERE t.id IN (SELECT tratamiento_id FROM inserted UNION SELECT tratamiento_id FROM deleted);
END;
GO

CREATE OR ALTER TRIGGER clinica.trg_seguimientos_outbox
ON clinica.seguimientos_tratamiento AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'TRATAMIENTO', t.id, 'U', replicacion.fn_json_tratamiento(t.id), CAST(t.row_ver AS BIGINT)
    FROM clinica.tratamientos t
    WHERE t.id IN (SELECT tratamiento_id FROM inserted);
END;
GO

-- Pagos: solo hacia MongoDB (trazabilidad); no forman parte de la contingencia
CREATE OR ALTER TRIGGER pagos.trg_pagos_outbox
ON pagos.pagos AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen, estado_supabase)
    SELECT 'PAGO', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_pago(i.id), CAST(i.row_ver AS BIGINT), 'NO_APLICA'
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;
END;
GO

-- Solicitudes: solo hacia MongoDB (trazabilidad del flujo)
CREATE OR ALTER TRIGGER laboratorio.trg_solicitudes_outbox
ON laboratorio.solicitudes_examen AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen, estado_supabase)
    SELECT 'SOLICITUD', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           (SELECT s.id AS id_origen, CAST(s.row_ver AS BIGINT) AS version_origen, s.codigo, s.paciente_id,
                   s.medico_solicitante_id, s.cita_id, s.estado, s.prioridad, s.subtotal, s.descuento, s.total,
                   s.created_at, s.updated_at,
                   JSON_QUERY(COALESCE((SELECT dt.id, dt.tipo_examen_id, te.codigo AS examen_codigo,
                                               dt.precio_unitario, dt.estado
                                        FROM laboratorio.solicitud_detalle dt
                                        JOIN laboratorio.tipos_examen te ON te.id = dt.tipo_examen_id
                                        WHERE dt.solicitud_id = s.id
                                        FOR JSON PATH), N'[]')) AS detalle
            FROM laboratorio.solicitudes_examen s WHERE s.id = i.id
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
           CAST(i.row_ver AS BIGINT), 'NO_APLICA'
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;
END;
GO

PRINT 'Script 04 completado: triggers de auditoría y outbox creados.';
GO
