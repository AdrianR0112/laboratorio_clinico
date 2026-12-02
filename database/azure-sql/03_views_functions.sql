/* =====================================================================
   Script 03: Funciones y vistas
   - Funciones fn_json_*: construyen el documento JSON que se replica
     (payload del outbox hacia Supabase y MongoDB Atlas).
   - Vistas: consultas de negocio para APIs, reportes y evidencias.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------
   Hora local del laboratorio (Ecuador, UTC-5). Azure SQL trabaja en UTC.
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_ahora_local()
RETURNS DATETIME2(0)
AS
BEGIN
    RETURN CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'SA Pacific Standard Time' AS DATETIME2(0));
END;
GO

/* =====================================================================
   FUNCIONES DE SERIALIZACIÓN PARA REPLICACIÓN
   ===================================================================== */
CREATE OR ALTER FUNCTION replicacion.fn_json_paciente(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT p.id AS id_origen, CAST(p.row_ver AS BIGINT) AS version_origen,
               p.usuario_id, p.cedula, p.nombres, p.apellidos, p.fecha_nacimiento,
               p.sexo, p.telefono, p.email, p.tipo_sangre, p.alergias, p.activo,
               p.created_at, p.updated_at
        FROM clinica.pacientes p
        WHERE p.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO

CREATE OR ALTER FUNCTION replicacion.fn_json_cita(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT c.id AS id_origen, CAST(c.row_ver AS BIGINT) AS version_origen,
               c.codigo, c.paciente_id, p.cedula AS paciente_cedula,
               CONCAT(p.nombres, N' ', p.apellidos) AS paciente_nombre,
               f.fecha, f.hora_inicio, f.hora_fin, c.estado, c.motivo, c.canal,
               c.cancelada_en, c.motivo_cancelacion, c.created_at, c.updated_at
        FROM agenda.citas c
        JOIN agenda.franjas_horarias f ON f.id = c.franja_id
        JOIN clinica.pacientes p       ON p.id = c.paciente_id
        WHERE c.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO

CREATE OR ALTER FUNCTION replicacion.fn_json_tipo_examen(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT t.id AS id_origen, CAST(t.row_ver AS BIGINT) AS version_origen,
               t.codigo, t.nombre, c.nombre AS categoria, t.descripcion, t.precio,
               t.tipo_muestra, t.requiere_ayuno, t.preparacion, t.tiempo_entrega_horas, t.activo,
               JSON_QUERY(COALESCE((
                   SELECT pe.id AS parametro_id, pe.nombre, pe.unidad, pe.valor_min, pe.valor_max,
                          pe.referencia_texto, pe.orden
                   FROM laboratorio.parametros_examen pe
                   WHERE pe.tipo_examen_id = t.id
                   ORDER BY pe.orden
                   FOR JSON PATH), N'[]')) AS parametros
        FROM laboratorio.tipos_examen t
        JOIN laboratorio.categorias_examen c ON c.id = t.categoria_id
        WHERE t.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO

CREATE OR ALTER FUNCTION replicacion.fn_json_resultado(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT r.id AS id_origen, CAST(r.row_ver AS BIGINT) AS version_origen,
               s.id AS solicitud_id, s.codigo AS solicitud_codigo,
               p.id AS paciente_id, p.cedula AS paciente_cedula,
               CONCAT(p.nombres, N' ', p.apellidos) AS paciente_nombre,
               te.id AS tipo_examen_id, te.codigo AS examen_codigo, te.nombre AS examen_nombre,
               ce.nombre AS categoria, d.codigo_muestra, d.fecha_toma_muestra,
               r.estado, r.conclusion, r.fecha_resultado, r.fecha_validacion, r.version,
               CONCAT(l.nombres, N' ', l.apellidos) AS laboratorista,
               CONCAT(m.nombres, N' ', m.apellidos) AS medico_solicitante,
               JSON_QUERY(COALESCE((
                   SELECT pe.id AS parametro_id, pe.nombre AS parametro, pe.unidad,
                          rv.valor_numerico, rv.valor_texto, pe.valor_min, pe.valor_max,
                          pe.referencia_texto, rv.fuera_rango, pe.orden
                   FROM laboratorio.resultado_valores rv
                   JOIN laboratorio.parametros_examen pe ON pe.id = rv.parametro_id
                   WHERE rv.resultado_id = r.id
                   ORDER BY pe.orden
                   FOR JSON PATH, INCLUDE_NULL_VALUES), N'[]')) AS valores,
               JSON_QUERY(COALESCE((
                   SELECT o.id, o.medico_id, CONCAT(mo.nombres, N' ', mo.apellidos) AS medico,
                          o.observacion, o.created_at AS fecha
                   FROM clinica.observaciones_medicas o
                   JOIN clinica.medicos mo ON mo.id = o.medico_id
                   WHERE o.resultado_id = r.id
                   ORDER BY o.created_at
                   FOR JSON PATH), N'[]')) AS observaciones
        FROM laboratorio.resultados r
        JOIN laboratorio.solicitud_detalle d   ON d.id  = r.detalle_id
        JOIN laboratorio.solicitudes_examen s  ON s.id  = d.solicitud_id
        JOIN clinica.pacientes p               ON p.id  = s.paciente_id
        JOIN laboratorio.tipos_examen te       ON te.id = d.tipo_examen_id
        JOIN laboratorio.categorias_examen ce  ON ce.id = te.categoria_id
        JOIN clinica.laboratoristas l          ON l.id  = r.laboratorista_id
        LEFT JOIN clinica.medicos m            ON m.id  = s.medico_solicitante_id
        WHERE r.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO

CREATE OR ALTER FUNCTION replicacion.fn_json_tratamiento(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT t.id AS id_origen, CAST(t.row_ver AS BIGINT) AS version_origen,
               t.paciente_id, p.cedula AS paciente_cedula,
               CONCAT(p.nombres, N' ', p.apellidos) AS paciente_nombre,
               t.medico_id, CONCAT(m.nombres, N' ', m.apellidos) AS medico_nombre,
               e.nombre AS especialidad, t.solicitud_id,
               t.diagnostico, t.cie10, t.descripcion, t.fecha_inicio, t.fecha_fin, t.estado,
               JSON_QUERY(COALESCE((
                   SELECT i.id, i.medicamento, i.dosis, i.frecuencia, i.duracion_dias, i.via, i.indicaciones
                   FROM clinica.tratamiento_indicaciones i
                   WHERE i.tratamiento_id = t.id
                   ORDER BY i.id
                   FOR JSON PATH), N'[]')) AS indicaciones,
               JSON_QUERY(COALESCE((
                   SELECT sg.id, sg.fecha, sg.nota, sg.evolucion
                   FROM clinica.seguimientos_tratamiento sg
                   WHERE sg.tratamiento_id = t.id
                   ORDER BY sg.fecha
                   FOR JSON PATH), N'[]')) AS seguimientos,
               t.created_at, t.updated_at
        FROM clinica.tratamientos t
        JOIN clinica.pacientes p      ON p.id = t.paciente_id
        JOIN clinica.medicos m        ON m.id = t.medico_id
        JOIN clinica.especialidades e ON e.id = m.especialidad_id
        WHERE t.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO

CREATE OR ALTER FUNCTION replicacion.fn_json_pago(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT pg.id AS id_origen, CAST(pg.row_ver AS BIGINT) AS version_origen,
               pg.codigo, pg.solicitud_id, s.codigo AS solicitud_codigo, pg.paciente_id,
               mp.codigo AS metodo, pg.monto, pg.moneda, pg.estado, pg.referencia_externa,
               pg.motivo_rechazo, pg.fecha_expiracion, pg.fecha_confirmacion,
               JSON_QUERY(COALESCE((
                   SELECT ev.id, ev.estado_anterior, ev.estado_nuevo, ev.origen,
                          ev.evento_externo_id, ev.created_at AS fecha
                   FROM pagos.pago_eventos ev
                   WHERE ev.pago_id = pg.id
                   ORDER BY ev.id
                   FOR JSON PATH), N'[]')) AS eventos,
               pg.created_at, pg.updated_at
        FROM pagos.pagos pg
        JOIN pagos.metodos_pago mp           ON mp.id = pg.metodo_id
        JOIN laboratorio.solicitudes_examen s ON s.id = pg.solicitud_id
        WHERE pg.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO

CREATE OR ALTER FUNCTION replicacion.fn_json_info_lab(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT i.id AS id_origen, CAST(i.row_ver AS BIGINT) AS version_origen,
               i.nombre, i.ruc, i.direccion, i.telefono, i.email, i.horario_texto,
               i.descripcion, i.sitio_web, i.updated_at
        FROM laboratorio.info_laboratorio i
        WHERE i.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO

/* =====================================================================
   VISTAS DE NEGOCIO
   ===================================================================== */

-- Usuarios con sus roles (sin exponer password_hash)
CREATE OR ALTER VIEW seguridad.vw_usuarios_roles
AS
SELECT u.id AS usuario_id, u.email, u.activo, u.email_verificado, u.bloqueado_hasta, u.ultimo_acceso,
       (SELECT STRING_AGG(r.codigo, ',') FROM seguridad.usuario_roles ur
         JOIN seguridad.roles r ON r.id = ur.rol_id WHERE ur.usuario_id = u.id) AS roles,
       p.id AS paciente_id, m.id AS medico_id, l.id AS laboratorista_id,
       CASE WHEN p.id IS NOT NULL THEN CONCAT(p.nombres, N' ', p.apellidos)
            WHEN m.id IS NOT NULL THEN CONCAT(m.nombres, N' ', m.apellidos)
            WHEN l.id IS NOT NULL THEN CONCAT(l.nombres, N' ', l.apellidos)
            ELSE u.email END AS nombre_completo
FROM seguridad.usuarios u
LEFT JOIN clinica.pacientes p      ON p.usuario_id = u.id
LEFT JOIN clinica.medicos m        ON m.usuario_id = u.id
LEFT JOIN clinica.laboratoristas l ON l.usuario_id = u.id;
GO

-- Agenda: franjas con cupo disponible desde ahora
CREATE OR ALTER VIEW agenda.vw_franjas_disponibles
AS
SELECT f.id AS franja_id, f.fecha, f.hora_inicio, f.hora_fin, f.capacidad, f.ocupados,
       f.capacidad - f.ocupados AS cupos_libres, f.estado
FROM agenda.franjas_horarias f
WHERE f.estado = 'DISPONIBLE'
  AND f.ocupados < f.capacidad
  AND DATEADD(SECOND, DATEDIFF(SECOND, CAST('00:00:00' AS TIME(0)), f.hora_inicio),
              CAST(f.fecha AS DATETIME2(0))) > dbo.fn_ahora_local();
GO

-- Citas con datos del paciente y del horario
CREATE OR ALTER VIEW agenda.vw_citas_detalle
AS
SELECT c.id AS cita_id, c.codigo, c.estado, c.motivo, c.canal, c.created_at,
       f.id AS franja_id, f.fecha, f.hora_inicio, f.hora_fin,
       p.id AS paciente_id, p.cedula, CONCAT(p.nombres, N' ', p.apellidos) AS paciente,
       p.email, p.telefono, c.cancelada_en, c.motivo_cancelacion
FROM agenda.citas c
JOIN agenda.franjas_horarias f ON f.id = c.franja_id
JOIN clinica.pacientes p       ON p.id = c.paciente_id;
GO

-- Solicitudes con estado de pago y avance de exámenes
CREATE OR ALTER VIEW laboratorio.vw_solicitudes_resumen
AS
SELECT s.id AS solicitud_id, s.codigo, s.estado, s.prioridad, s.total, s.observaciones, s.created_at,
       p.id AS paciente_id, p.cedula, CONCAT(p.nombres, N' ', p.apellidos) AS paciente,
       CONCAT(m.nombres, N' ', m.apellidos) AS medico_solicitante,
       (SELECT COUNT(*) FROM laboratorio.solicitud_detalle d WHERE d.solicitud_id = s.id) AS total_examenes,
       (SELECT COUNT(*) FROM laboratorio.solicitud_detalle d WHERE d.solicitud_id = s.id AND d.estado = 'COMPLETADO') AS examenes_completados,
       (SELECT TOP (1) pg.estado FROM pagos.pagos pg WHERE pg.solicitud_id = s.id ORDER BY pg.id DESC) AS ultimo_estado_pago
FROM laboratorio.solicitudes_examen s
JOIN clinica.pacientes p   ON p.id = s.paciente_id
LEFT JOIN clinica.medicos m ON m.id = s.medico_solicitante_id;
GO

-- Resultados publicados por paciente (una fila por parámetro) -> base de la réplica de contingencia
CREATE OR ALTER VIEW laboratorio.vw_resultados_paciente
AS
SELECT p.id AS paciente_id, p.cedula, CONCAT(p.nombres, N' ', p.apellidos) AS paciente,
       s.id AS solicitud_id, s.codigo AS solicitud_codigo,
       r.id AS resultado_id, r.estado AS estado_resultado, r.version, r.fecha_resultado, r.fecha_validacion,
       te.codigo AS examen_codigo, te.nombre AS examen, ce.nombre AS categoria,
       pe.nombre AS parametro, pe.unidad, rv.valor_numerico, rv.valor_texto,
       pe.valor_min, pe.valor_max, pe.referencia_texto, rv.fuera_rango, r.conclusion,
       CONCAT(l.nombres, N' ', l.apellidos) AS laboratorista
FROM laboratorio.resultados r
JOIN laboratorio.solicitud_detalle d   ON d.id  = r.detalle_id
JOIN laboratorio.solicitudes_examen s  ON s.id  = d.solicitud_id
JOIN clinica.pacientes p               ON p.id  = s.paciente_id
JOIN laboratorio.tipos_examen te       ON te.id = d.tipo_examen_id
JOIN laboratorio.categorias_examen ce  ON ce.id = te.categoria_id
JOIN clinica.laboratoristas l          ON l.id  = r.laboratorista_id
JOIN laboratorio.resultado_valores rv  ON rv.resultado_id = r.id
JOIN laboratorio.parametros_examen pe  ON pe.id = rv.parametro_id
WHERE r.estado IN ('PUBLICADO','CORREGIDO');
GO

-- Pagos con método, solicitud y paciente
CREATE OR ALTER VIEW pagos.vw_pagos_resumen
AS
SELECT pg.id AS pago_id, pg.codigo, pg.estado, pg.monto, pg.moneda, mp.codigo AS metodo, mp.nombre AS metodo_nombre,
       pg.referencia_externa, pg.motivo_rechazo, pg.created_at, pg.fecha_confirmacion, pg.fecha_expiracion,
       s.id AS solicitud_id, s.codigo AS solicitud_codigo, s.estado AS estado_solicitud,
       p.id AS paciente_id, p.cedula, CONCAT(p.nombres, N' ', p.apellidos) AS paciente,
       (SELECT COUNT(*) FROM pagos.pago_eventos e WHERE e.pago_id = pg.id) AS total_eventos
FROM pagos.pagos pg
JOIN pagos.metodos_pago mp            ON mp.id = pg.metodo_id
JOIN laboratorio.solicitudes_examen s ON s.id  = pg.solicitud_id
JOIN clinica.pacientes p              ON p.id  = pg.paciente_id;
GO

-- Tratamientos con médico, número de indicaciones y último seguimiento
CREATE OR ALTER VIEW clinica.vw_tratamientos_paciente
AS
SELECT t.id AS tratamiento_id, t.estado, t.diagnostico, t.cie10, t.fecha_inicio, t.fecha_fin,
       p.id AS paciente_id, p.cedula, CONCAT(p.nombres, N' ', p.apellidos) AS paciente,
       m.id AS medico_id, CONCAT(m.nombres, N' ', m.apellidos) AS medico, e.nombre AS especialidad,
       (SELECT COUNT(*) FROM clinica.tratamiento_indicaciones i WHERE i.tratamiento_id = t.id) AS total_indicaciones,
       (SELECT TOP (1) sg.evolucion FROM clinica.seguimientos_tratamiento sg
         WHERE sg.tratamiento_id = t.id ORDER BY sg.fecha DESC) AS ultima_evolucion
FROM clinica.tratamientos t
JOIN clinica.pacientes p      ON p.id = t.paciente_id
JOIN clinica.medicos m        ON m.id = t.medico_id
JOIN clinica.especialidades e ON e.id = m.especialidad_id;
GO

-- Estado de la replicación por destino (pendientes, errores, retraso)
CREATE OR ALTER VIEW replicacion.vw_estado_replicacion
AS
SELECT 'SUPABASE' AS destino,
       SUM(CASE WHEN estado_supabase = 'OK' THEN 1 ELSE 0 END)                       AS sincronizados,
       SUM(CASE WHEN estado_supabase IN ('PENDIENTE','PROCESANDO') THEN 1 ELSE 0 END) AS pendientes,
       SUM(CASE WHEN estado_supabase = 'ERROR' THEN 1 ELSE 0 END)                    AS con_error,
       SUM(CASE WHEN estado_supabase = 'FALLIDO' THEN 1 ELSE 0 END)                  AS fallidos,
       MIN(CASE WHEN estado_supabase IN ('PENDIENTE','ERROR') THEN created_at END)   AS pendiente_mas_antiguo,
       MAX(sync_supabase_en)                                                         AS ultima_sincronizacion,
       AVG(CASE WHEN sync_supabase_en IS NOT NULL
                THEN CAST(DATEDIFF_BIG(MILLISECOND, created_at, sync_supabase_en) AS BIGINT) END)        AS lag_promedio_ms
FROM replicacion.sync_outbox
UNION ALL
SELECT 'MONGO',
       SUM(CASE WHEN estado_mongo = 'OK' THEN 1 ELSE 0 END),
       SUM(CASE WHEN estado_mongo IN ('PENDIENTE','PROCESANDO') THEN 1 ELSE 0 END),
       SUM(CASE WHEN estado_mongo = 'ERROR' THEN 1 ELSE 0 END),
       SUM(CASE WHEN estado_mongo = 'FALLIDO' THEN 1 ELSE 0 END),
       MIN(CASE WHEN estado_mongo IN ('PENDIENTE','ERROR') THEN created_at END),
       MAX(sync_mongo_en),
       AVG(CASE WHEN sync_mongo_en IS NOT NULL
                THEN CAST(DATEDIFF_BIG(MILLISECOND, created_at, sync_mongo_en) AS BIGINT) END)
FROM replicacion.sync_outbox;
GO

-- Tablero del administrador (una fila con indicadores)
CREATE OR ALTER VIEW dbo.vw_dashboard_admin
AS
SELECT
    (SELECT COUNT(*) FROM clinica.pacientes WHERE activo = 1)                                   AS pacientes_activos,
    (SELECT COUNT(*) FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id = c.franja_id
      WHERE f.fecha = CAST(dbo.fn_ahora_local() AS DATE) AND c.estado <> 'CANCELADA')           AS citas_hoy,
    (SELECT COUNT(*) FROM agenda.citas WHERE estado IN ('RESERVADA','CONFIRMADA'))              AS citas_pendientes,
    (SELECT COUNT(*) FROM laboratorio.solicitudes_examen WHERE estado IN ('PAGADA','EN_PROCESO')) AS solicitudes_en_proceso,
    (SELECT COUNT(*) FROM laboratorio.resultados WHERE estado = 'BORRADOR')                     AS resultados_por_validar,
    (SELECT COUNT(*) FROM laboratorio.resultados WHERE estado IN ('PUBLICADO','CORREGIDO'))     AS resultados_publicados,
    (SELECT COALESCE(SUM(monto),0) FROM pagos.pagos WHERE estado = 'APROBADO')                  AS ingresos_totales,
    (SELECT COUNT(*) FROM pagos.pagos WHERE estado IN ('RECHAZADO','EXPIRADO'))                 AS pagos_fallidos,
    (SELECT COUNT(*) FROM clinica.tratamientos WHERE estado = 'ACTIVO')                         AS tratamientos_activos,
    (SELECT COUNT(*) FROM notificaciones.notificaciones WHERE estado = 'PENDIENTE')             AS notificaciones_pendientes,
    (SELECT COUNT(*) FROM replicacion.sync_outbox
      WHERE estado_supabase IN ('PENDIENTE','ERROR') OR estado_mongo IN ('PENDIENTE','ERROR'))  AS eventos_sin_replicar;
GO

PRINT 'Script 03 completado: funciones y vistas creadas.';
GO
