/* =====================================================================
   Script 07: Consultas SQL que evidencian el funcionamiento del sistema
   (capturar resultados como evidencia de ejecución en Azure SQL)
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* 1. Información pública del laboratorio y catálogo (portal Flutter) */
SELECT nombre, direccion, telefono, horario_texto FROM laboratorio.info_laboratorio;

SELECT c.nombre AS categoria, t.codigo, t.nombre, t.precio, t.tipo_muestra,
       t.requiere_ayuno, t.tiempo_entrega_horas,
       (SELECT COUNT(*) FROM laboratorio.parametros_examen p WHERE p.tipo_examen_id = t.id) AS parametros
FROM laboratorio.tipos_examen t
JOIN laboratorio.categorias_examen c ON c.id = t.categoria_id
WHERE t.activo = 1
ORDER BY c.nombre, t.nombre;

/* 2. Agenda: próximas franjas con cupo */
SELECT TOP (20) * FROM agenda.vw_franjas_disponibles ORDER BY fecha, hora_inicio;

/* 3. Citas de un paciente (portal del paciente) */
SELECT codigo, fecha, hora_inicio, estado, canal, motivo
FROM agenda.vw_citas_detalle
WHERE cedula = '1850000001'
ORDER BY fecha DESC, hora_inicio DESC;

/* 4. Citas por estado y por día */
SELECT estado, COUNT(*) AS total FROM agenda.citas GROUP BY estado ORDER BY total DESC;

SELECT f.fecha, COUNT(c.id) AS citas_activas, SUM(f.capacidad) / NULLIF(COUNT(DISTINCT f.id),0) AS cap_media
FROM agenda.franjas_horarias f
LEFT JOIN agenda.citas c ON c.franja_id = f.id AND c.estado <> 'CANCELADA'
GROUP BY f.fecha
HAVING COUNT(c.id) > 0
ORDER BY f.fecha;

/* 5. Solicitudes con avance de exámenes y estado del último pago */
SELECT * FROM laboratorio.vw_solicitudes_resumen ORDER BY solicitud_id;

/* 6. Pagos: ingresos por método y estado */
SELECT metodo, estado, COUNT(*) AS cantidad, SUM(monto) AS monto_total
FROM pagos.vw_pagos_resumen
GROUP BY metodo, estado
ORDER BY metodo, estado;

/* 7. Pagos rechazados / expirados y su historial de eventos (tratamiento de pagos fallidos) */
SELECT p.codigo, p.estado, p.motivo_rechazo, e.estado_anterior, e.estado_nuevo, e.origen,
       e.evento_externo_id, e.created_at
FROM pagos.pagos p
JOIN pagos.pago_eventos e ON e.pago_id = p.id
WHERE p.estado IN ('RECHAZADO','EXPIRADO')
ORDER BY p.id, e.id;

/* 8. Solicitudes que necesitaron más de un intento de pago */
SELECT s.codigo, COUNT(p.id) AS intentos,
       STRING_AGG(CONCAT(p.codigo, ':', p.estado), ' -> ') WITHIN GROUP (ORDER BY p.id) AS secuencia
FROM laboratorio.solicitudes_examen s
JOIN pagos.pagos p ON p.solicitud_id = s.id
GROUP BY s.codigo
HAVING COUNT(p.id) > 1;

/* 9. Resultados publicados de un paciente con valores y rango de referencia */
SELECT solicitud_codigo, examen, parametro, valor_numerico, valor_texto, unidad,
       valor_min, valor_max, referencia_texto, fuera_rango, estado_resultado, version
FROM laboratorio.vw_resultados_paciente
WHERE cedula = (SELECT TOP (1) cedula FROM laboratorio.vw_resultados_paciente ORDER BY resultado_id)
ORDER BY solicitud_codigo, examen, parametro;

/* 10. Resultados con valores fuera de rango (alertas para el médico) */
SELECT DISTINCT paciente, cedula, examen, parametro, valor_numerico, valor_min, valor_max
FROM laboratorio.vw_resultados_paciente
WHERE fuera_rango = 1
ORDER BY paciente, examen;

/* 11. Resultados pendientes de validación (bandeja del laboratorista) */
SELECT r.id AS resultado_id, s.codigo AS solicitud, t.nombre AS examen, r.fecha_resultado,
       CONCAT(l.nombres, ' ', l.apellidos) AS laboratorista
FROM laboratorio.resultados r
JOIN laboratorio.solicitud_detalle d  ON d.id = r.detalle_id
JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id
JOIN laboratorio.tipos_examen t       ON t.id = d.tipo_examen_id
JOIN clinica.laboratoristas l         ON l.id = r.laboratorista_id
WHERE r.estado = 'BORRADOR';

/* 12. Historial clínico completo de un paciente: cita -> pago -> examen -> resultado -> tratamiento */
DECLARE @paciente INT = (SELECT TOP (1) paciente_id FROM clinica.tratamientos ORDER BY id);
SELECT c.codigo AS cita, f.fecha AS fecha_cita, c.estado AS estado_cita,
       s.codigo AS solicitud, s.estado AS estado_solicitud, s.total,
       pg.codigo AS pago, pg.estado AS estado_pago, mp.codigo AS metodo,
       t.nombre AS examen, d.estado AS estado_examen, r.estado AS estado_resultado, r.conclusion,
       tr.diagnostico, tr.estado AS estado_tratamiento
FROM laboratorio.solicitudes_examen s
LEFT JOIN agenda.citas c              ON c.id = s.cita_id
LEFT JOIN agenda.franjas_horarias f   ON f.id = c.franja_id
LEFT JOIN pagos.pagos pg              ON pg.solicitud_id = s.id AND pg.estado = 'APROBADO'
LEFT JOIN pagos.metodos_pago mp       ON mp.id = pg.metodo_id
JOIN laboratorio.solicitud_detalle d  ON d.solicitud_id = s.id
JOIN laboratorio.tipos_examen t       ON t.id = d.tipo_examen_id
LEFT JOIN laboratorio.resultados r    ON r.detalle_id = d.id
LEFT JOIN clinica.tratamientos tr     ON tr.solicitud_id = s.id
WHERE s.paciente_id = @paciente
ORDER BY s.id, t.nombre;

/* 13. Tratamientos con indicaciones y seguimiento */
SELECT * FROM clinica.vw_tratamientos_paciente ORDER BY tratamiento_id;

SELECT t.id AS tratamiento, i.medicamento, i.dosis, i.frecuencia, i.duracion_dias, i.via
FROM clinica.tratamientos t JOIN clinica.tratamiento_indicaciones i ON i.tratamiento_id = t.id
ORDER BY t.id, i.id;

/* 14. Productividad por laboratorista */
SELECT CONCAT(l.nombres, ' ', l.apellidos) AS laboratorista, l.area,
       COUNT(DISTINCT d.id) AS muestras_tomadas,
       COUNT(DISTINCT r.id) AS resultados_registrados,
       SUM(CASE WHEN r.validado_por = l.id THEN 1 ELSE 0 END) AS resultados_validados
FROM clinica.laboratoristas l
LEFT JOIN laboratorio.solicitud_detalle d ON d.laboratorista_id = l.id
LEFT JOIN laboratorio.resultados r        ON r.detalle_id = d.id
GROUP BY l.nombres, l.apellidos, l.area;

/* 15. Exámenes más solicitados e ingresos generados */
SELECT t.codigo, t.nombre, COUNT(*) AS veces_solicitado, SUM(d.precio_unitario) AS ingreso_bruto
FROM laboratorio.solicitud_detalle d
JOIN laboratorio.tipos_examen t ON t.id = d.tipo_examen_id
GROUP BY t.codigo, t.nombre
ORDER BY veces_solicitado DESC;

/* 16. Tablero del administrador */
SELECT * FROM dbo.vw_dashboard_admin;

/* 17. Usuarios, roles y permisos (sin hash de contraseña) */
SELECT usuario_id, email, roles, nombre_completo, activo, ultimo_acceso FROM seguridad.vw_usuarios_roles ORDER BY usuario_id;

SELECT r.codigo AS rol, COUNT(rp.permiso_id) AS permisos,
       STRING_AGG(p.codigo, ', ') AS lista
FROM seguridad.roles r
JOIN seguridad.rol_permisos rp ON rp.rol_id = r.id
JOIN seguridad.permisos p      ON p.id = rp.permiso_id
GROUP BY r.codigo;

/* 18. Accesos al sistema y bloqueos */
SELECT email, exito, motivo, ip, created_at FROM auditoria.accesos ORDER BY id DESC;

/* 19. Auditoría: historial de cambios de un pago (antes/después en JSON) */
DECLARE @pago INT = (SELECT TOP (1) id FROM pagos.pagos WHERE estado = 'APROBADO' ORDER BY id);
SELECT id, accion, usuario_app, instancia_api,
       JSON_VALUE(valores_antes,   '$.estado') AS estado_antes,
       JSON_VALUE(valores_despues, '$.estado') AS estado_despues,
       created_at
FROM auditoria.auditoria_cambios
WHERE tabla = 'pagos.pagos' AND registro_id = @pago
ORDER BY id;

SELECT tabla, accion, COUNT(*) AS cambios FROM auditoria.auditoria_cambios GROUP BY tabla, accion ORDER BY tabla, accion;

/* 20. Replicación: eventos del outbox por entidad y estado por destino */
SELECT entidad, estado_supabase, estado_mongo, COUNT(*) AS eventos
FROM replicacion.sync_outbox
GROUP BY entidad, estado_supabase, estado_mongo
ORDER BY entidad;

SELECT * FROM replicacion.vw_estado_replicacion;
SELECT * FROM replicacion.sync_checkpoint;
SELECT TOP (20) * FROM replicacion.sync_ejecuciones ORDER BY id DESC;   -- llenada por el worker real

/* Payload que recibirá Supabase/MongoDB para un resultado publicado */
SELECT TOP (1) id, entidad, entidad_id, version_origen, payload
FROM replicacion.sync_outbox WHERE entidad = 'RESULTADO' ORDER BY id DESC;

/* 20-b. Consistencia Azure SQL vs Supabase: mismos conteos y versión máxima por entidad.
         Comparar con: SELECT * FROM contingencia.vw_estado_sync;  (Supabase) */
SELECT 'PACIENTE' AS entidad, COUNT(*) AS registros, MAX(CAST(row_ver AS BIGINT)) AS max_version FROM clinica.pacientes
UNION ALL SELECT 'CITA',        COUNT(*), MAX(CAST(row_ver AS BIGINT)) FROM agenda.citas
UNION ALL SELECT 'RESULTADO',   COUNT(*), MAX(CAST(row_ver AS BIGINT)) FROM laboratorio.resultados WHERE estado IN ('PUBLICADO','CORREGIDO')
UNION ALL SELECT 'TRATAMIENTO', COUNT(*), MAX(CAST(row_ver AS BIGINT)) FROM clinica.tratamientos
UNION ALL SELECT 'TIPO_EXAMEN', COUNT(*), MAX(CAST(row_ver AS BIGINT)) FROM laboratorio.tipos_examen
UNION ALL SELECT 'INFO_LAB',    COUNT(*), MAX(CAST(row_ver AS BIGINT)) FROM laboratorio.info_laboratorio
ORDER BY entidad;

/* 21. Notificaciones por plantilla y estado */
SELECT pl.codigo, n.estado, COUNT(*) AS total
FROM notificaciones.notificaciones n
JOIN notificaciones.plantillas pl ON pl.id = n.plantilla_id
GROUP BY pl.codigo, n.estado
ORDER BY pl.codigo;

/* =====================================================================
   22. VERIFICACIONES DE INTEGRIDAD (todas deben devolver 0 filas)
   ===================================================================== */
-- a) Cupos: ocupados debe coincidir con las citas activas de la franja
SELECT f.id, f.ocupados, COUNT(c.id) AS citas_activas
FROM agenda.franjas_horarias f
LEFT JOIN agenda.citas c ON c.franja_id = f.id AND c.estado <> 'CANCELADA'
GROUP BY f.id, f.ocupados
HAVING f.ocupados <> COUNT(c.id);

-- b) Ninguna franja sobrevendida
SELECT f.id, f.capacidad, COUNT(c.id) AS citas_activas
FROM agenda.franjas_horarias f
JOIN agenda.citas c ON c.franja_id = f.id AND c.estado <> 'CANCELADA'
GROUP BY f.id, f.capacidad
HAVING COUNT(c.id) > f.capacidad;

-- c) Total de la solicitud = suma de sus detalles - descuento
SELECT s.id, s.total, SUM(d.precio_unitario) - s.descuento AS calculado
FROM laboratorio.solicitudes_examen s
JOIN laboratorio.solicitud_detalle d ON d.solicitud_id = s.id
GROUP BY s.id, s.total, s.descuento
HAVING s.total <> SUM(d.precio_unitario) - s.descuento;

-- d) Solicitudes pagadas/en proceso/completadas sin pago aprobado
SELECT s.id, s.codigo, s.estado
FROM laboratorio.solicitudes_examen s
WHERE s.estado IN ('PAGADA','EN_PROCESO','COMPLETADA')
  AND NOT EXISTS (SELECT 1 FROM pagos.pagos p WHERE p.solicitud_id = s.id AND p.estado = 'APROBADO');

-- e) Más de un pago aprobado por solicitud
SELECT solicitud_id, COUNT(*) FROM pagos.pagos WHERE estado = 'APROBADO' GROUP BY solicitud_id HAVING COUNT(*) > 1;

-- f) Resultados publicados sin valores
SELECT r.id FROM laboratorio.resultados r
WHERE r.estado IN ('PUBLICADO','CORREGIDO')
  AND NOT EXISTS (SELECT 1 FROM laboratorio.resultado_valores v WHERE v.resultado_id = r.id);

-- g) Resultados publicados que no generaron evento de replicación
SELECT r.id FROM laboratorio.resultados r
WHERE r.estado IN ('PUBLICADO','CORREGIDO')
  AND NOT EXISTS (SELECT 1 FROM replicacion.sync_outbox o WHERE o.entidad = 'RESULTADO' AND o.entidad_id = r.id);
GO
