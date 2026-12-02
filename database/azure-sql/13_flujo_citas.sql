/* =====================================================================
   13. Flujo de recepción de citas (laboratorio)

   RESERVADA ──► CONFIRMADA («Llegó»: se registra la llegada) ──► ATENDIDA (automático al tomar la muestra)
       └──────────────► NO_ASISTIO (solo cuando ya pasó la hora de la cita)

   Reglas nuevas:
     1. Registrar llegada (CONFIRMADA): solo el día de la cita y solo desde RESERVADA.
     2. No asistió: solo cuando ya pasó la hora de inicio de la cita.
     3. Atendida: nunca en una cita futura. Se marca sola cuando se toma la primera muestra de una solicitud
        vinculada a la cita (trigger sobre laboratorio.solicitud_detalle).
     4. Un paciente solo puede tener una cita activa (RESERVADA o CONFIRMADA) por día.
     5. Una cita solo puede tener una solicitud de exámenes vigente (no anulada).

   Se puede ejecutar más de una vez (CREATE OR ALTER / índices protegidos con IF NOT EXISTS).
   ===================================================================== */

-- 1) Reserva: una cita activa por paciente y día (además de las reglas existentes)
CREATE OR ALTER PROCEDURE agenda.sp_reservar_cita
    @paciente_id INT,
    @franja_id   INT,
    @motivo      NVARCHAR(300) = NULL,
    @canal       VARCHAR(15)   = 'WEB_FLUTTER',
    @cita_id     INT           = NULL OUTPUT,
    @codigo      VARCHAR(20)   = NULL OUTPUT,
    @espera_prueba CHAR(8)     = NULL      -- SOLO pruebas de concurrencia (Fase VI): retardo tras tomar el bloqueo
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @capacidad SMALLINT, @ocupados SMALLINT, @estado VARCHAR(12), @fecha DATE, @hora TIME(0), @n BIGINT,
            @recurso NVARCHAR(255), @bloqueo INT;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.pacientes WHERE id = @paciente_id AND activo = 1)
            THROW 50014, N'El paciente no existe o está inactivo.', 1;

        BEGIN TRAN;
            SELECT @capacidad = capacidad, @ocupados = ocupados, @estado = estado,
                   @fecha = fecha, @hora = hora_inicio
            FROM agenda.franjas_horarias WITH (UPDLOCK, HOLDLOCK, ROWLOCK)
            WHERE id = @franja_id;

            -- Misma ventana de carrera que la versión sin control: aquí la otra sesión queda en espera
            IF @espera_prueba IS NOT NULL WAITFOR DELAY @espera_prueba;

            IF @capacidad IS NULL OR @estado = 'BLOQUEADA'
                THROW 50011, N'La franja horaria no existe o no está disponible.', 1;
            IF DATEADD(SECOND, DATEDIFF(SECOND, CAST('00:00:00' AS TIME(0)), @hora), CAST(@fecha AS DATETIME2(0))) <= dbo.fn_ahora_local()
                THROW 50013, N'No se puede reservar una franja en el pasado.', 1;

            -- Serializa las reservas del mismo paciente para el mismo día (aunque sean franjas distintas)
            SET @recurso = CONCAT(N'agenda:cita:paciente:', @paciente_id, N':', CONVERT(CHAR(10), @fecha, 23));
            EXEC @bloqueo = sys.sp_getapplock @Resource = @recurso, @LockMode = 'Exclusive',
                                              @LockOwner = 'Transaction', @LockTimeout = 10000;
            IF @bloqueo < 0 THROW 50020, N'Otra reserva del mismo paciente está en curso. Intente nuevamente.', 1;

            IF EXISTS (SELECT 1 FROM agenda.citas
                       WHERE paciente_id = @paciente_id AND franja_id = @franja_id AND estado <> 'CANCELADA')
                THROW 50012, N'El paciente ya tiene una cita en esta franja.', 1;
            IF EXISTS (SELECT 1 FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id = c.franja_id
                       WHERE c.paciente_id = @paciente_id AND f.fecha = @fecha AND c.estado IN ('RESERVADA', 'CONFIRMADA'))
                THROW 50012, N'El paciente ya tiene una cita activa ese día. Cancélela o use la existente.', 1;
            IF @ocupados >= @capacidad
                THROW 50010, N'La franja horaria ya no tiene cupos disponibles.', 1;

            UPDATE agenda.franjas_horarias
            SET ocupados   = ocupados + 1,
                estado     = CASE WHEN ocupados + 1 >= capacidad THEN 'LLENA' ELSE 'DISPONIBLE' END,
                updated_at = SYSUTCDATETIME()
            WHERE id = @franja_id;

            SET @n = NEXT VALUE FOR agenda.seq_cita;
            SET @codigo = CONCAT('CIT-', RIGHT(CONCAT('000000', @n), 6));

            INSERT INTO agenda.citas (codigo, paciente_id, franja_id, estado, motivo, canal)
            VALUES (@codigo, @paciente_id, @franja_id, 'RESERVADA', @motivo, @canal);
            SET @cita_id = SCOPE_IDENTITY();

            DECLARE @vars NVARCHAR(MAX) =
                (SELECT @codigo AS codigo, @fecha AS fecha, CONVERT(VARCHAR(5), @hora, 108) AS hora
                 FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            EXEC notificaciones.sp_encolar_paciente 'CITA_CONFIRMADA', @paciente_id, @vars, 'CITA', @cita_id;
        COMMIT;

        SELECT @cita_id AS cita_id, @codigo AS codigo, 'RESERVADA' AS estado, @fecha AS fecha, @hora AS hora_inicio;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        -- Violación del índice único filtrado o del CHECK: se traduce a error de negocio
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 50012, N'El paciente ya tiene una cita en esta franja.', 1;
        IF ERROR_NUMBER() = 547 AND ERROR_MESSAGE() LIKE N'%ck_fra_ocupados%'
            THROW 50010, N'La franja horaria ya no tiene cupos disponibles.', 1;
        THROW;
    END CATCH
END;
GO

-- 2) Cambios de estado con reglas de fecha y hora
CREATE OR ALTER PROCEDURE agenda.sp_actualizar_estado_cita
    @cita_id      INT,
    @estado_nuevo VARCHAR(12),
    @row_ver      BINARY(8) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @rv BINARY(8), @fecha DATE, @hora TIME(0), @ahora DATETIME2(0) = dbo.fn_ahora_local(),
            @inicio DATETIME2(0);
    BEGIN TRY
        BEGIN TRAN;
            SELECT @estado = c.estado, @rv = c.row_ver, @fecha = f.fecha, @hora = f.hora_inicio
            FROM agenda.citas c WITH (UPDLOCK, ROWLOCK)
            JOIN agenda.franjas_horarias f ON f.id = c.franja_id
            WHERE c.id = @cita_id;
            IF @estado IS NULL THROW 50015, N'Cita no encontrada.', 1;
            IF @row_ver IS NOT NULL AND @row_ver <> @rv
                THROW 50020, N'La cita fue modificada por otro usuario.', 1;
            IF NOT ((@estado = 'RESERVADA'  AND @estado_nuevo IN ('CONFIRMADA','ATENDIDA','NO_ASISTIO'))
                 OR (@estado = 'CONFIRMADA' AND @estado_nuevo IN ('ATENDIDA','NO_ASISTIO')))
                THROW 50016, N'Transición de estado de cita no permitida.', 1;

            SET @inicio = DATEADD(SECOND, DATEDIFF(SECOND, CAST('00:00:00' AS TIME(0)), @hora), CAST(@fecha AS DATETIME2(0)));
            IF @estado_nuevo = 'CONFIRMADA' AND @fecha <> CAST(@ahora AS DATE)
                THROW 50016, N'La llegada solo se registra el día de la cita.', 1;
            IF @estado_nuevo = 'NO_ASISTIO' AND @inicio > @ahora
                THROW 50016, N'Solo se puede marcar «No asistió» cuando ya pasó la hora de la cita.', 1;
            IF @estado_nuevo = 'ATENDIDA' AND @fecha > CAST(@ahora AS DATE)
                THROW 50016, N'No se puede atender una cita de una fecha futura.', 1;

            UPDATE agenda.citas SET estado = @estado_nuevo, updated_at = SYSUTCDATETIME() WHERE id = @cita_id;
        COMMIT;
        SELECT @cita_id AS cita_id, @estado_nuevo AS estado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- 3) Atendida automática: al tomar la primera muestra de una solicitud vinculada a una cita
CREATE OR ALTER TRIGGER laboratorio.trg_detalle_muestra_cita
ON laboratorio.solicitud_detalle AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(codigo_muestra) RETURN;
    UPDATE c
    SET estado = 'ATENDIDA', updated_at = SYSUTCDATETIME()
    FROM agenda.citas c
    WHERE c.estado IN ('RESERVADA', 'CONFIRMADA')
      AND c.id IN (SELECT s.cita_id
                   FROM inserted i
                   JOIN deleted d ON d.id = i.id
                   JOIN laboratorio.solicitudes_examen s ON s.id = i.solicitud_id
                   WHERE i.codigo_muestra IS NOT NULL AND d.codigo_muestra IS NULL AND s.cita_id IS NOT NULL);
END;
GO

-- 4) Una sola solicitud vigente por cita. Si ya hay duplicados, no se crea el índice (la API también lo valida).
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'uq_sol_cita_vigente' AND object_id = OBJECT_ID('laboratorio.solicitudes_examen'))
BEGIN
    IF EXISTS (SELECT cita_id FROM laboratorio.solicitudes_examen
               WHERE cita_id IS NOT NULL AND estado IN ('PENDIENTE_PAGO','PAGADA','EN_PROCESO','COMPLETADA')
               GROUP BY cita_id HAVING COUNT(*) > 1)
        PRINT 'AVISO: hay citas con más de una solicitud vigente; no se creó uq_sol_cita_vigente. La API impide nuevas duplicadas.';
    ELSE
        CREATE UNIQUE INDEX uq_sol_cita_vigente ON laboratorio.solicitudes_examen (cita_id)
            WHERE cita_id IS NOT NULL AND estado IN ('PENDIENTE_PAGO','PAGADA','EN_PROCESO','COMPLETADA');
END;
GO

PRINT 'Script 13 completado: flujo de recepción de citas.';
GO
