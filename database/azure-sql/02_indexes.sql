/* =====================================================================
   Script 02: Índices de rendimiento e índices únicos filtrados
   (los únicos filtrados son reglas de negocio / control de concurrencia)
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------- Reglas de integridad mediante índices únicos filtrados ---------- */

-- Un paciente no puede tener dos citas activas en la misma franja
CREATE UNIQUE INDEX ux_citas_paciente_franja_activa
    ON agenda.citas (paciente_id, franja_id)
    WHERE estado <> 'CANCELADA';

-- Solo puede existir UN pago aprobado por solicitud (evita doble cobro concurrente)
CREATE UNIQUE INDEX ux_pagos_solicitud_aprobado
    ON pagos.pagos (solicitud_id)
    WHERE estado = 'APROBADO';

-- Referencia externa de la pasarela única cuando existe
CREATE UNIQUE INDEX ux_pagos_referencia_externa
    ON pagos.pagos (referencia_externa)
    WHERE referencia_externa IS NOT NULL;

-- Idempotencia de webhooks: un evento externo se procesa una sola vez
CREATE UNIQUE INDEX ux_pago_eventos_externo
    ON pagos.pago_eventos (evento_externo_id)
    WHERE evento_externo_id IS NOT NULL;

-- Código de muestra único cuando existe
CREATE UNIQUE INDEX ux_detalle_codigo_muestra
    ON laboratorio.solicitud_detalle (codigo_muestra)
    WHERE codigo_muestra IS NOT NULL;

-- Una cuenta de usuario solo puede pertenecer a un paciente
CREATE UNIQUE INDEX ux_pacientes_usuario
    ON clinica.pacientes (usuario_id)
    WHERE usuario_id IS NOT NULL;

-- Un solo pago abierto (pendiente/procesando) por solicitud y método
CREATE UNIQUE INDEX ux_pagos_abierto_solicitud_metodo
    ON pagos.pagos (solicitud_id, metodo_id)
    WHERE estado IN ('PENDIENTE','PROCESANDO');
GO

/* ---------- Índices sobre claves foráneas y búsquedas frecuentes ---------- */
CREATE INDEX ix_usuario_roles_rol          ON seguridad.usuario_roles (rol_id);
CREATE INDEX ix_rol_permisos_permiso       ON seguridad.rol_permisos (permiso_id);
CREATE INDEX ix_refresh_tokens_usuario     ON seguridad.refresh_tokens (usuario_id, revocado) INCLUDE (expira_en);

CREATE INDEX ix_pacientes_apellidos        ON clinica.pacientes (apellidos, nombres);
CREATE INDEX ix_medicos_especialidad       ON clinica.medicos (especialidad_id);

CREATE INDEX ix_tipos_examen_categoria     ON laboratorio.tipos_examen (categoria_id) WHERE activo = 1;
CREATE INDEX ix_parametros_tipo            ON laboratorio.parametros_examen (tipo_examen_id, orden);

CREATE INDEX ix_franjas_fecha_estado       ON agenda.franjas_horarias (fecha, estado) INCLUDE (hora_inicio, hora_fin, capacidad, ocupados);
CREATE INDEX ix_citas_franja_estado        ON agenda.citas (franja_id, estado);
CREATE INDEX ix_citas_paciente_estado      ON agenda.citas (paciente_id, estado) INCLUDE (franja_id);

CREATE INDEX ix_solicitudes_paciente       ON laboratorio.solicitudes_examen (paciente_id, estado) INCLUDE (total, created_at);
CREATE INDEX ix_solicitudes_medico         ON laboratorio.solicitudes_examen (medico_solicitante_id) WHERE medico_solicitante_id IS NOT NULL;
CREATE INDEX ix_solicitudes_cita           ON laboratorio.solicitudes_examen (cita_id) WHERE cita_id IS NOT NULL;
CREATE INDEX ix_detalle_tipo               ON laboratorio.solicitud_detalle (tipo_examen_id);
CREATE INDEX ix_detalle_estado             ON laboratorio.solicitud_detalle (estado) INCLUDE (solicitud_id, laboratorista_id);
CREATE INDEX ix_detalle_laboratorista      ON laboratorio.solicitud_detalle (laboratorista_id) WHERE laboratorista_id IS NOT NULL;

CREATE INDEX ix_resultados_estado          ON laboratorio.resultados (estado, fecha_resultado);
CREATE INDEX ix_resultados_laboratorista   ON laboratorio.resultados (laboratorista_id);
CREATE INDEX ix_resultado_valores_param    ON laboratorio.resultado_valores (parametro_id);
CREATE INDEX ix_reportes_resultado         ON laboratorio.reportes_pdf (resultado_id) WHERE resultado_id IS NOT NULL;
CREATE INDEX ix_reportes_solicitud         ON laboratorio.reportes_pdf (solicitud_id) WHERE solicitud_id IS NOT NULL;

CREATE INDEX ix_observaciones_resultado    ON clinica.observaciones_medicas (resultado_id);
CREATE INDEX ix_observaciones_medico       ON clinica.observaciones_medicas (medico_id);
CREATE INDEX ix_tratamientos_paciente      ON clinica.tratamientos (paciente_id, estado);
CREATE INDEX ix_tratamientos_medico        ON clinica.tratamientos (medico_id);
CREATE INDEX ix_indicaciones_tratamiento   ON clinica.tratamiento_indicaciones (tratamiento_id);
CREATE INDEX ix_seguimientos_tratamiento   ON clinica.seguimientos_tratamiento (tratamiento_id, fecha);

CREATE INDEX ix_pagos_solicitud            ON pagos.pagos (solicitud_id, estado);
CREATE INDEX ix_pagos_paciente             ON pagos.pagos (paciente_id);
CREATE INDEX ix_pagos_expiracion           ON pagos.pagos (fecha_expiracion) WHERE estado IN ('PENDIENTE','PROCESANDO');
CREATE INDEX ix_pago_eventos_pago          ON pagos.pago_eventos (pago_id, created_at);

CREATE INDEX ix_notificaciones_pendientes  ON notificaciones.notificaciones (programada_en) WHERE estado = 'PENDIENTE';
CREATE INDEX ix_notificaciones_usuario     ON notificaciones.notificaciones (usuario_id) WHERE usuario_id IS NOT NULL;

CREATE INDEX ix_auditoria_tabla_registro   ON auditoria.auditoria_cambios (tabla, registro_id);
CREATE INDEX ix_auditoria_fecha            ON auditoria.auditoria_cambios (created_at);
CREATE INDEX ix_log_eventos_fecha          ON auditoria.log_eventos (created_at, nivel);
CREATE INDEX ix_log_eventos_correlation    ON auditoria.log_eventos (correlation_id) WHERE correlation_id IS NOT NULL;
CREATE INDEX ix_accesos_email_fecha        ON auditoria.accesos (email, created_at);
CREATE INDEX ix_health_componente_fecha    ON auditoria.health_status (componente, created_at);

-- Lectura incremental del outbox por destino (solo filas no sincronizadas)
CREATE INDEX ix_outbox_supabase_pend       ON replicacion.sync_outbox (id)
    INCLUDE (estado_supabase, intentos_supabase, tomado_supabase_en)
    WHERE estado_supabase IN ('PENDIENTE','ERROR','PROCESANDO');
CREATE INDEX ix_outbox_mongo_pend          ON replicacion.sync_outbox (id)
    INCLUDE (estado_mongo, intentos_mongo, tomado_mongo_en)
    WHERE estado_mongo IN ('PENDIENTE','ERROR','PROCESANDO');
CREATE INDEX ix_outbox_entidad             ON replicacion.sync_outbox (entidad, entidad_id);
CREATE INDEX ix_ejecuciones_destino_fecha  ON replicacion.sync_ejecuciones (destino, inicio);
GO

PRINT 'Script 02 completado: índices creados.';
GO
