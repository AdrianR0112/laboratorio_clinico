/*
   14. Agenda de recepción y vínculo opcional de solicitudes.
   Ejecutar después del script 13. Reejecutable; no modifica datos históricos.
   Las citas son gratuitas. Vincular, cambiar o quitar una cita no cambia pagos.
   Llegada: solo RESERVADA y el día de la cita; inasistencia: solo sin llegada.
   ATENDIDA: automática al registrar una muestra el día de la cita vinculada.
*/
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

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
            IF NOT (@estado = 'RESERVADA' AND @estado_nuevo IN ('CONFIRMADA','NO_ASISTIO'))
                THROW 50016, N'Transición de estado de cita no permitida.', 1;

            SET @inicio = DATEADD(SECOND, DATEDIFF(SECOND, CAST('00:00:00' AS TIME(0)), @hora), CAST(@fecha AS DATETIME2(0)));
            IF @estado_nuevo = 'CONFIRMADA' AND @fecha <> CAST(@ahora AS DATE)
                THROW 50016, N'La llegada solo se registra el día de la cita.', 1;
            IF @estado_nuevo = 'NO_ASISTIO' AND @inicio >= @ahora
                THROW 50016, N'Solo se puede marcar «No asistió» cuando ya pasó la hora de la cita.', 1;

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
    JOIN agenda.franjas_horarias f ON f.id = c.franja_id
    WHERE f.fecha = CAST(dbo.fn_ahora_local() AS DATE)
      AND c.estado IN ('RESERVADA', 'CONFIRMADA')
      AND c.id IN (SELECT s.cita_id
                   FROM inserted i
                   JOIN deleted d ON d.id = i.id
                   JOIN laboratorio.solicitudes_examen s ON s.id = i.solicitud_id
                   WHERE i.codigo_muestra IS NOT NULL AND d.codigo_muestra IS NULL AND s.cita_id IS NOT NULL
                     AND s.estado IN ('PAGADA','EN_PROCESO'));
END;
GO

-- Vínculo explícito, con comprobación de concurrencia y sin efectos sobre el pago.
CREATE OR ALTER PROCEDURE laboratorio.sp_vincular_cita
    @solicitud_id INT,
    @cita_id INT = NULL,
    @cita_anterior_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @paciente_id INT, @actual INT, @estado VARCHAR(15), @fecha DATE;
    BEGIN TRY
        BEGIN TRAN;
            SELECT @paciente_id = paciente_id, @actual = cita_id, @estado = estado
            FROM laboratorio.solicitudes_examen WITH (UPDLOCK, HOLDLOCK)
            WHERE id = @solicitud_id;
            IF @paciente_id IS NULL THROW 50033, N'Solicitud no encontrada.', 1;
            IF ISNULL(@actual, 0) <> ISNULL(@cita_anterior_id, 0)
                THROW 50020, N'El vínculo cambió. Consulte la solicitud antes de volver a intentarlo.', 1;
            IF @estado NOT IN ('PENDIENTE_PAGO','PAGADA')
                THROW 50030, N'El vínculo solo se cambia antes de iniciar la toma de muestras.', 1;
            IF EXISTS (SELECT 1 FROM laboratorio.solicitud_detalle WITH (UPDLOCK, HOLDLOCK)
                       WHERE solicitud_id = @solicitud_id AND codigo_muestra IS NOT NULL)
                THROW 50030, N'La solicitud ya tiene muestras; se conserva su cita para el seguimiento.', 1;

            IF @cita_id IS NOT NULL
            BEGIN
                SELECT @fecha = f.fecha
                FROM agenda.citas c WITH (UPDLOCK, HOLDLOCK)
                JOIN agenda.franjas_horarias f ON f.id = c.franja_id
                WHERE c.id = @cita_id AND c.paciente_id = @paciente_id
                  AND c.estado IN ('RESERVADA','CONFIRMADA');
                IF @fecha IS NULL
                    THROW 50016, N'Elija una cita activa del mismo paciente.', 1;
                IF @fecha < CAST(dbo.fn_ahora_local() AS DATE)
                    THROW 50016, N'No se puede vincular una cita de un día anterior.', 1;
                IF EXISTS (SELECT 1 FROM laboratorio.solicitudes_examen WITH (UPDLOCK, HOLDLOCK)
                           WHERE cita_id = @cita_id AND estado <> 'ANULADA' AND id <> @solicitud_id)
                    THROW 50030, N'La cita ya tiene una solicitud vigente. Elija otra cita.', 1;
            END;

            UPDATE laboratorio.solicitudes_examen SET cita_id = @cita_id, updated_at = SYSUTCDATETIME()
            WHERE id = @solicitud_id;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE laboratorio.sp_crear_solicitud
    @paciente_id            INT,
    @examenes_json          NVARCHAR(MAX),
    @medico_solicitante_id  INT           = NULL,
    @cita_id                INT           = NULL,
    @prioridad              VARCHAR(8)    = 'NORMAL',
    @descuento              DECIMAL(10,2) = 0,
    @observaciones          NVARCHAR(500) = NULL,
    @solicitud_id           INT           = NULL OUTPUT,
    @codigo                 VARCHAR(20)   = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @ex TABLE (tipo_examen_id INT PRIMARY KEY);
    DECLARE @subtotal DECIMAL(10,2), @n BIGINT;
    BEGIN TRY
        IF ISJSON(@examenes_json) <> 1 THROW 50021, N'Formato JSON de exámenes inválido.', 1;

        INSERT INTO @ex (tipo_examen_id)
        SELECT DISTINCT j.tipo_examen_id
        FROM OPENJSON(@examenes_json) WITH (tipo_examen_id INT '$.tipo_examen_id') j
        WHERE j.tipo_examen_id IS NOT NULL;

        IF NOT EXISTS (SELECT 1 FROM @ex) THROW 50023, N'La solicitud debe incluir al menos un examen.', 1;
        IF EXISTS (SELECT 1 FROM @ex e
                   WHERE NOT EXISTS (SELECT 1 FROM laboratorio.tipos_examen t WHERE t.id = e.tipo_examen_id AND t.activo = 1))
            THROW 50022, N'Uno o más exámenes no existen o están inactivos.', 1;
        IF NOT EXISTS (SELECT 1 FROM clinica.pacientes WHERE id = @paciente_id AND activo = 1)
            THROW 50014, N'El paciente no existe o está inactivo.', 1;
        IF @medico_solicitante_id IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM clinica.medicos WHERE id = @medico_solicitante_id AND activo = 1)
            THROW 50050, N'Médico solicitante inválido.', 1;
        SELECT @subtotal = SUM(t.precio) FROM @ex e JOIN laboratorio.tipos_examen t ON t.id = e.tipo_examen_id;
        IF @descuento < 0 OR @descuento > @subtotal THROW 50024, N'Descuento inválido.', 1;

        BEGIN TRAN;
            SET @n = NEXT VALUE FOR laboratorio.seq_solicitud;
            SET @codigo = CONCAT('SOL-', RIGHT(CONCAT('000000', @n), 6));

            INSERT INTO laboratorio.solicitudes_examen (codigo, paciente_id, medico_solicitante_id, cita_id,
                                                        prioridad, observaciones)
            VALUES (@codigo, @paciente_id, @medico_solicitante_id, NULL, @prioridad, @observaciones);
            SET @solicitud_id = SCOPE_IDENTITY();

            INSERT INTO laboratorio.solicitud_detalle (solicitud_id, tipo_examen_id, precio_unitario)
            SELECT @solicitud_id, t.id, t.precio
            FROM @ex e JOIN laboratorio.tipos_examen t ON t.id = e.tipo_examen_id;

            UPDATE laboratorio.solicitudes_examen
            SET subtotal = @subtotal, descuento = @descuento, total = @subtotal - @descuento,
                updated_at = SYSUTCDATETIME()
            WHERE id = @solicitud_id;
            IF @cita_id IS NOT NULL
                EXEC laboratorio.sp_vincular_cita @solicitud_id = @solicitud_id,
                     @cita_id = @cita_id, @cita_anterior_id = NULL;
        COMMIT;

        SELECT @solicitud_id AS solicitud_id, @codigo AS codigo, @subtotal - @descuento AS total, 'PENDIENTE_PAGO' AS estado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Aprobar un pago solo afecta a su solicitud; nunca registra la llegada a una cita.
CREATE OR ALTER PROCEDURE pagos.sp_confirmar_pago
    @pago_id            INT           = NULL,
    @referencia_externa VARCHAR(120)  = NULL,
    @estado_nuevo       VARCHAR(12),
    @origen             VARCHAR(10)   = 'WEBHOOK',
    @evento_externo_id  VARCHAR(120)  = NULL,
    @payload_json       NVARCHAR(MAX) = NULL,
    @motivo_rechazo     NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @id INT, @estado_actual VARCHAR(12), @solicitud_id INT, @paciente_id INT, @monto DECIMAL(10,2),
            @codigo VARCHAR(20), @vars NVARCHAR(MAX);
    BEGIN TRY
        IF @estado_nuevo NOT IN ('APROBADO','RECHAZADO','EXPIRADO','REEMBOLSADO')
            THROW 50031, N'Estado de pago no válido para confirmación.', 1;
        IF @payload_json IS NOT NULL AND ISJSON(@payload_json) <> 1
            THROW 50021, N'Payload JSON inválido.', 1;

        IF @evento_externo_id IS NOT NULL
           AND EXISTS (SELECT 1 FROM pagos.pago_eventos WHERE evento_externo_id = @evento_externo_id)
        BEGIN
            SELECT 'DUPLICADO' AS resultado, pago_id, estado_nuevo AS estado
            FROM pagos.pago_eventos WHERE evento_externo_id = @evento_externo_id;
            RETURN;
        END

        BEGIN TRAN;
            SELECT @id = id, @estado_actual = estado, @solicitud_id = solicitud_id, @paciente_id = paciente_id,
                   @monto = monto, @codigo = codigo
            FROM pagos.pagos WITH (UPDLOCK, ROWLOCK)
            WHERE (@pago_id IS NOT NULL AND id = @pago_id)
               OR (@pago_id IS NULL AND referencia_externa = @referencia_externa);

            IF @id IS NULL THROW 50033, N'Pago no encontrado.', 1;

            IF @estado_actual = @estado_nuevo
            BEGIN
                COMMIT;
                SELECT 'SIN_CAMBIO' AS resultado, @id AS pago_id, @estado_actual AS estado;
                RETURN;
            END

            IF NOT ((@estado_actual IN ('PENDIENTE','PROCESANDO') AND @estado_nuevo IN ('APROBADO','RECHAZADO','EXPIRADO'))
                 OR (@estado_actual = 'APROBADO' AND @estado_nuevo = 'REEMBOLSADO'))
                THROW 50031, N'Transición de estado de pago no permitida.', 1;

            IF @estado_nuevo = 'APROBADO'
               AND EXISTS (SELECT 1 FROM pagos.pagos WHERE solicitud_id = @solicitud_id AND estado = 'APROBADO')
                THROW 50032, N'La solicitud ya tiene un pago aprobado.', 1;

            INSERT INTO pagos.pago_eventos (pago_id, estado_anterior, estado_nuevo, origen, evento_externo_id, payload_json)
            VALUES (@id, @estado_actual, @estado_nuevo, @origen, @evento_externo_id, @payload_json);

            UPDATE pagos.pagos
            SET estado             = @estado_nuevo,
                fecha_confirmacion = CASE WHEN @estado_nuevo IN ('APROBADO','REEMBOLSADO') THEN SYSUTCDATETIME() ELSE fecha_confirmacion END,
                motivo_rechazo     = CASE WHEN @estado_nuevo = 'RECHAZADO' THEN COALESCE(@motivo_rechazo, N'Rechazado por la pasarela de pago')
                                          WHEN @estado_nuevo = 'EXPIRADO'  THEN COALESCE(@motivo_rechazo, N'Pago no confirmado dentro del tiempo límite')
                                          ELSE motivo_rechazo END,
                updated_at         = SYSUTCDATETIME()
            WHERE id = @id;

            SET @vars = (SELECT @codigo AS pago, @monto AS monto, @estado_nuevo AS estado,
                                COALESCE(@motivo_rechazo, N'') AS motivo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);

            IF @estado_nuevo = 'APROBADO'
            BEGIN
                UPDATE laboratorio.solicitudes_examen SET estado = 'PAGADA', updated_at = SYSUTCDATETIME()
                WHERE id = @solicitud_id AND estado = 'PENDIENTE_PAGO';

                -- Otros intentos abiertos de la misma solicitud quedan sin efecto
                UPDATE pagos.pagos
                SET estado = 'EXPIRADO', motivo_rechazo = N'Solicitud pagada mediante otro intento', updated_at = SYSUTCDATETIME()
                WHERE solicitud_id = @solicitud_id AND id <> @id AND estado IN ('PENDIENTE','PROCESANDO');

                EXEC notificaciones.sp_encolar_paciente 'PAGO_APROBADO', @paciente_id, @vars, 'PAGO', @id;
            END
            ELSE IF @estado_nuevo IN ('RECHAZADO','EXPIRADO')
                EXEC notificaciones.sp_encolar_paciente 'PAGO_RECHAZADO', @paciente_id, @vars, 'PAGO', @id;
            ELSE IF @estado_nuevo = 'REEMBOLSADO'
                UPDATE laboratorio.solicitudes_examen SET estado = 'ANULADA', updated_at = SYSUTCDATETIME()
                WHERE id = @solicitud_id AND estado = 'PAGADA';
        COMMIT;

        SELECT 'PROCESADO' AS resultado, @id AS pago_id, @estado_nuevo AS estado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        -- Dos webhooks idénticos simultáneos: el segundo choca con el índice único -> duplicado
        IF ERROR_NUMBER() IN (2601, 2627) AND ERROR_MESSAGE() LIKE N'%ux_pago_eventos_externo%'
        BEGIN
            SELECT 'DUPLICADO' AS resultado, @id AS pago_id, @estado_nuevo AS estado;
            RETURN;
        END
        IF ERROR_NUMBER() IN (2601, 2627) AND ERROR_MESSAGE() LIKE N'%ux_pagos_solicitud_aprobado%'
            THROW 50032, N'La solicitud ya tiene un pago aprobado.', 1;
        THROW;
    END CATCH
END;
GO

PRINT 'Script 14 completado: recepción y solicitudes independientes.';
GO
