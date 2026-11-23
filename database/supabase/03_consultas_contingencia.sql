-- =====================================================================
-- SUPABASE – Script 03: consultas permitidas en modo contingencia
-- (las mismas que ejecutan las APIs cuando dbo.sp_health_check de Azure SQL falla)
-- =====================================================================

-- 1. Resultados publicados de un paciente (portal Flutter) – por id o por cédula
SELECT * FROM contingencia.fn_resultados_por_paciente(1);
SELECT * FROM contingencia.fn_resultados_por_cedula('1850000001');

-- 2. Detalle tabular de resultados con rangos de referencia
SELECT solicitud_codigo, examen_nombre, parametro, valor_numerico, valor_texto, unidad,
       valor_min, valor_max, referencia_texto, fuera_rango
FROM contingencia.vw_resultados_paciente
WHERE paciente_cedula = '1850000001'
ORDER BY fecha_resultado DESC, examen_nombre, orden;

-- 3. Próximas citas de un paciente
SELECT codigo, fecha, hora_inicio, estado FROM contingencia.vw_citas_proximas
WHERE paciente_id = 1 ORDER BY fecha, hora_inicio;

-- 4. Agenda del día (laboratorista, solo lectura)
SELECT codigo, hora_inicio, paciente_nombre, estado FROM contingencia.citas_r
WHERE fecha = (now() AT TIME ZONE 'America/Guayaquil')::date AND estado <> 'CANCELADA'
ORDER BY hora_inicio;

-- 5. Tratamientos activos del paciente con indicaciones
SELECT diagnostico, medico_nombre, fecha_inicio,
       jsonb_array_length(indicaciones) AS num_indicaciones, indicaciones
FROM contingencia.vw_tratamientos_activos WHERE paciente_id = 1;

-- 6. Catálogo de exámenes e información pública del laboratorio
SELECT codigo, nombre, categoria, precio, requiere_ayuno, preparacion
FROM contingencia.tipos_examen_r WHERE activo ORDER BY categoria, nombre;
SELECT nombre, direccion, telefono, horario_texto FROM contingencia.info_laboratorio_r;

-- =====================================================================
-- EVIDENCIAS DE REPLICACIÓN Y CONSISTENCIA
-- =====================================================================
-- 7. Registros y versión máxima por entidad
--    Comparar con la consulta equivalente en Azure SQL (07_consultas_evidencia.sql, sección 20-b).
SELECT * FROM contingencia.vw_estado_sync ORDER BY entidad;

-- 8. Últimos eventos recibidos y latencia Azure -> Supabase
SELECT outbox_id, entidad, entidad_id, operacion, aplicado, motivo,
       origen_creado_en, recibido_en,
       EXTRACT(EPOCH FROM (recibido_en - origen_creado_en)) * 1000 AS latencia_ms
FROM contingencia.sync_log ORDER BY outbox_id DESC LIMIT 50;

-- 9. Latencia promedio y eventos descartados por versión obsoleta
SELECT entidad,
       COUNT(*)                                                          AS eventos,
       COUNT(*) FILTER (WHERE aplicado)                                  AS aplicados,
       COUNT(*) FILTER (WHERE NOT aplicado)                              AS obsoletos_o_ignorados,
       ROUND(AVG(EXTRACT(EPOCH FROM (recibido_en - origen_creado_en)) * 1000)::numeric, 1) AS latencia_prom_ms
FROM contingencia.sync_log GROUP BY entidad ORDER BY entidad;

-- 10. Huecos en la secuencia del outbox (posibles eventos perdidos; esperado: solo ids NO_APLICA de pagos/solicitudes)
SELECT s.id AS outbox_faltante
FROM generate_series((SELECT MIN(outbox_id) FROM contingencia.sync_log),
                     (SELECT MAX(outbox_id) FROM contingencia.sync_log)) AS s(id)
LEFT JOIN contingencia.sync_log l ON l.outbox_id = s.id
WHERE l.outbox_id IS NULL
LIMIT 100;

-- 11. Prueba de idempotencia: el primer llamado registra el evento, el segundo devuelve DUPLICADO
--     (se usa una entidad no replicada para no alterar datos)
-- SELECT contingencia.fn_aplicar_evento(-1, 'PAGO', 'U', '{"id_origen":1,"version_origen":1}'::jsonb);  -- IGNORADO
-- SELECT contingencia.fn_aplicar_evento(-1, 'PAGO', 'U', '{"id_origen":1,"version_origen":1}'::jsonb);  -- DUPLICADO
-- DELETE FROM contingencia.sync_log WHERE outbox_id = -1;
