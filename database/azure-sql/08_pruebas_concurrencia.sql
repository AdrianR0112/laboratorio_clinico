/* =====================================================================
   Script 08: Prueba de control de concurrencia (Fase VI)
   Escenario crítico: dos pacientes reservan SIMULTÁNEAMENTE la misma
   franja horaria que tiene UN solo cupo.

   Se compara:
     A) agenda.sp_reservar_cita_sin_control  -> lectura sin bloqueo + escritura
        diferida  => "lost update": 2 citas en 1 cupo (inconsistencia).
     B) agenda.sp_reservar_cita              -> UPDLOCK/HOLDLOCK + transacción
        + CHECK + índice único  => la 2.ª reserva se rechaza (error 50010).

   CÓMO EJECUTAR
   -------------
   Paso 0: ejecutar la sección PREPARACIÓN (una vez) en cualquier ventana.
   Paso 1: abrir DOS ventanas/conexiones (SSMS, Azure Data Studio o sqlcmd).
   Paso 2: pegar la consulta "SESIÓN 1" en una y "SESIÓN 2" en la otra y
           ejecutarlas con menos de 5 segundos de diferencia.
   Paso 3: ejecutar la sección VERIFICACIÓN.

   Alternativa automática desde PowerShell (lanza ambas sesiones en paralelo):
     $cs = '-S <servidor>.database.windows.net -d <base> -U <usuario> -P <clave> -I'
     Start-Job { sqlcmd $using:cs.Split(' ') -Q "EXEC agenda.sp_reservar_cita_sin_control 20, <franjaA>, '00:00:05', @medico_id=1" }
     Start-Job { sqlcmd $using:cs.Split(' ') -Q "EXEC agenda.sp_reservar_cita_sin_control 21, <franjaA>, '00:00:05', @medico_id=2" }
     Get-Job | Wait-Job | Receive-Job
   (La prueba de carga con N clientes concurrentes contra la API se hace en la Fase X.)
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   PREPARACIÓN: dos franjas de prueba con capacidad 1 (dentro de 7 días, 21:00 y 21:30)
   ===================================================================== */
DECLARE @dia DATE = DATEADD(DAY, 7, CAST(dbo.fn_ahora_local() AS DATE));

DELETE c FROM agenda.citas c
JOIN agenda.franjas_horarias f ON f.id = c.franja_id
WHERE f.fecha = @dia AND f.hora_inicio IN ('21:00','21:30');
DELETE FROM agenda.franjas_horarias WHERE fecha = @dia AND hora_inicio IN ('21:00','21:30');

INSERT INTO agenda.franjas_horarias (fecha, hora_inicio, hora_fin, capacidad)
VALUES (@dia, '21:00', '21:30', 1),   -- Franja A: prueba SIN control
       (@dia, '21:30', '22:00', 1);   -- Franja B: prueba CON control

SELECT id AS franja_id, fecha, hora_inicio, capacidad, ocupados,
       CASE hora_inicio WHEN '21:00' THEN 'A (sin control)' ELSE 'B (con control)' END AS uso
FROM agenda.franjas_horarias
WHERE fecha = @dia AND hora_inicio IN ('21:00','21:30');
GO

/* =====================================================================
   ESCENARIO A – SIN CONTROL DE CONCURRENCIA
   ===================================================================== */
-- SESIÓN 1 ----------------------------------------------------------
DECLARE @franjaA INT = (SELECT id FROM agenda.franjas_horarias
                        WHERE fecha = DATEADD(DAY, 7, CAST(dbo.fn_ahora_local() AS DATE)) AND hora_inicio = '21:00');
DECLARE @t0 DATETIME2(3) = SYSUTCDATETIME();
BEGIN TRY
    EXEC agenda.sp_reservar_cita_sin_control @paciente_id = 20, @franja_id = @franjaA, @espera = '00:00:05', @medico_id = 1;
    SELECT 'SESION 1 - SIN CONTROL' AS sesion, 'RESERVA OK' AS resultado, DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME()) AS ms;
END TRY
BEGIN CATCH
    SELECT 'SESION 1 - SIN CONTROL' AS sesion, ERROR_NUMBER() AS error, ERROR_MESSAGE() AS mensaje;
END CATCH
GO

-- SESIÓN 2 (ejecutar en OTRA ventana inmediatamente después) --------
DECLARE @franjaA INT = (SELECT id FROM agenda.franjas_horarias
                        WHERE fecha = DATEADD(DAY, 7, CAST(dbo.fn_ahora_local() AS DATE)) AND hora_inicio = '21:00');
DECLARE @t0 DATETIME2(3) = SYSUTCDATETIME();
BEGIN TRY
    EXEC agenda.sp_reservar_cita_sin_control @paciente_id = 21, @franja_id = @franjaA, @espera = '00:00:05', @medico_id = 2;
    SELECT 'SESION 2 - SIN CONTROL' AS sesion, 'RESERVA OK' AS resultado, DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME()) AS ms;
END TRY
BEGIN CATCH
    SELECT 'SESION 2 - SIN CONTROL' AS sesion, ERROR_NUMBER() AS error, ERROR_MESSAGE() AS mensaje;
END CATCH
GO

/* =====================================================================
   ESCENARIO B – CON CONTROL DE CONCURRENCIA (procedimiento de producción)
   Se usa @espera_prueba para abrir la misma ventana de 5 s: la sesión 2
   queda BLOQUEADA esperando el UPDLOCK y, al continuar, ve el cupo agotado.
   ===================================================================== */
-- SESIÓN 1 ----------------------------------------------------------
DECLARE @franjaB INT = (SELECT id FROM agenda.franjas_horarias
                        WHERE fecha = DATEADD(DAY, 7, CAST(dbo.fn_ahora_local() AS DATE)) AND hora_inicio = '21:30');
DECLARE @t0 DATETIME2(3) = SYSUTCDATETIME();
BEGIN TRY
    EXEC agenda.sp_reservar_cita @paciente_id = 22, @franja_id = @franjaB, @canal = 'ANGULAR', @medico_id = 1, @espera_prueba = '00:00:05';
    SELECT 'SESION 1 - CON CONTROL' AS sesion, 'RESERVA OK' AS resultado, DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME()) AS ms;
END TRY
BEGIN CATCH
    SELECT 'SESION 1 - CON CONTROL' AS sesion, ERROR_NUMBER() AS error, ERROR_MESSAGE() AS mensaje,
           DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME()) AS ms;
END CATCH
GO

-- SESIÓN 2 (ejecutar en OTRA ventana inmediatamente después) --------
DECLARE @franjaB INT = (SELECT id FROM agenda.franjas_horarias
                        WHERE fecha = DATEADD(DAY, 7, CAST(dbo.fn_ahora_local() AS DATE)) AND hora_inicio = '21:30');
DECLARE @t0 DATETIME2(3) = SYSUTCDATETIME();
BEGIN TRY
    EXEC agenda.sp_reservar_cita @paciente_id = 23, @franja_id = @franjaB, @canal = 'ANGULAR', @medico_id = 1, @espera_prueba = '00:00:05';
    SELECT 'SESION 2 - CON CONTROL' AS sesion, 'RESERVA OK' AS resultado, DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME()) AS ms;
END TRY
BEGIN CATCH
    -- Esperado: 50010 "La franja horaria ya no tiene cupos disponibles." tras ~5 s de espera por el bloqueo
    SELECT 'SESION 2 - CON CONTROL' AS sesion, ERROR_NUMBER() AS error, ERROR_MESSAGE() AS mensaje,
           DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME()) AS ms;
END CATCH
GO

/* =====================================================================
   (Opcional) Observar el bloqueo mientras la sesión 1 del escenario B espera:
   ===================================================================== */
SELECT r.session_id, r.blocking_session_id, r.wait_type, r.wait_time AS espera_ms, t.text
FROM sys.dm_exec_requests r
CROSS APPLY sys.dm_exec_sql_text(r.sql_handle) t
WHERE r.blocking_session_id <> 0;
GO

/* =====================================================================
   VERIFICACIÓN / COMPARACIÓN
   ===================================================================== */
DECLARE @dia DATE = DATEADD(DAY, 7, CAST(dbo.fn_ahora_local() AS DATE));
SELECT CASE f.hora_inicio WHEN '21:00' THEN 'A - SIN CONTROL' ELSE 'B - CON CONTROL' END AS escenario,
       f.capacidad,
       f.ocupados                                       AS ocupados_registrados,
       COUNT(c.id)                                      AS citas_reales,
       CASE WHEN COUNT(c.id) > f.capacidad OR COUNT(c.id) <> f.ocupados
            THEN 'INCONSISTENTE (sobreventa / lost update)' ELSE 'CONSISTENTE' END AS diagnostico
FROM agenda.franjas_horarias f
LEFT JOIN agenda.citas c ON c.franja_id = f.id AND c.estado <> 'CANCELADA'
WHERE f.fecha = @dia AND f.hora_inicio IN ('21:00','21:30')
GROUP BY f.hora_inicio, f.capacidad, f.ocupados
ORDER BY f.hora_inicio;

SELECT c.codigo, c.paciente_id, c.franja_id, c.estado, c.created_at
FROM agenda.citas c
JOIN agenda.franjas_horarias f ON f.id = c.franja_id
WHERE f.fecha = @dia AND f.hora_inicio IN ('21:00','21:30')
ORDER BY c.franja_id, c.id;
GO

/* =====================================================================
   PRUEBA ADICIONAL: control optimista (ROWVERSION) en la cancelación
   Dos operadores cargan la misma cita y ambos intentan modificarla:
   el segundo recibe 50020 porque row_ver cambió.
   ===================================================================== */
DECLARE @cita INT = (SELECT TOP (1) id FROM agenda.citas WHERE estado = 'RESERVADA' ORDER BY id DESC);
DECLARE @rv BINARY(8) = (SELECT row_ver FROM agenda.citas WHERE id = @cita);   -- ambos leen la misma versión

EXEC agenda.sp_cancelar_cita @cita_id = @cita, @motivo = N'Operador 1', @row_ver = @rv;   -- operador 1: OK
BEGIN TRY
    EXEC agenda.sp_cancelar_cita @cita_id = @cita, @motivo = N'Operador 2 con datos desactualizados', @row_ver = @rv;
END TRY
BEGIN CATCH
    SELECT 'OPERADOR 2' AS sesion, ERROR_NUMBER() AS error, ERROR_MESSAGE() AS mensaje;   -- esperado 50020
END CATCH
GO

/* =====================================================================
   LIMPIEZA (opcional): restaurar consistencia de la franja A tras la prueba
   ===================================================================== */
-- UPDATE f SET ocupados = x.cnt, estado = CASE WHEN x.cnt >= f.capacidad THEN 'LLENA' ELSE 'DISPONIBLE' END
-- FROM agenda.franjas_horarias f
-- CROSS APPLY (SELECT COUNT(*) cnt FROM agenda.citas c WHERE c.franja_id = f.id AND c.estado <> 'CANCELADA') x
-- WHERE f.fecha = DATEADD(DAY, 7, CAST(dbo.fn_ahora_local() AS DATE)) AND f.hora_inicio = '21:00';
