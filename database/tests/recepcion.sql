/* Solo en base aislada creada con 01..06, 13 y 14. Nunca en la base operativa. */
IF DB_NAME() NOT LIKE 'codex_recepcion_test_%'
    THROW 51000, 'Esta prueba requiere una base aislada codex_recepcion_test_*.', 1;
GO
SET NOCOUNT ON;
GO
CREATE OR ALTER PROCEDURE dbo.test_error @sql NVARCHAR(MAX), @esperado INT
AS
BEGIN
    BEGIN TRY
        EXEC sys.sp_executesql @sql;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = @esperado RETURN;
        THROW;
    END CATCH;
    THROW 51000, 'No se produjo el error esperado.', 1;
END;
GO
DECLARE @hoy DATE = CAST(dbo.fn_ahora_local() AS DATE), @franja INT, @cita INT, @otra INT,
        @sol INT, @sol2 INT, @detalle INT, @sql NVARCHAR(MAX), @total DECIMAL(10,2), @pago INT;
INSERT agenda.franjas_horarias (fecha,hora_inicio,hora_fin,capacidad,ocupados)
VALUES (@hoy,'00:00:01','00:00:02',20,5);
SET @franja = SCOPE_IDENTITY();
INSERT agenda.citas (codigo,paciente_id,franja_id) VALUES ('TEST-HOY',1,@franja);
SET @cita = SCOPE_IDENTITY();

-- Sin solicitud y sin pago se puede registrar la llegada.
EXEC agenda.sp_actualizar_estado_cita @cita, 'CONFIRMADA';
IF NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id=@cita AND estado='CONFIRMADA')
    THROW 51000, 'No se registro la llegada gratuita.', 1;
SET @sql=CONCAT('EXEC agenda.sp_actualizar_estado_cita ',@cita,', ''NO_ASISTIO'';');
EXEC dbo.test_error @sql,50016;
SET @sql=CONCAT('EXEC agenda.sp_actualizar_estado_cita ',@cita,', ''ATENDIDA'';');
EXEC dbo.test_error @sql,50016;

-- Crear sin vínculo no elige la cita de hoy automáticamente.
EXEC laboratorio.sp_crear_solicitud @paciente_id=1,@examenes_json=N'[{"tipo_examen_id":1}]',@solicitud_id=@sol OUTPUT;
IF EXISTS (SELECT 1 FROM laboratorio.solicitudes_examen WHERE id=@sol AND cita_id IS NOT NULL)
    THROW 51000, 'Se vinculo implicitamente.', 1;
EXEC laboratorio.sp_vincular_cita @sol,@cita,NULL;
SET @sql=CONCAT('EXEC laboratorio.sp_vincular_cita ',@sol,',NULL,NULL;');
EXEC dbo.test_error @sql,50020;

-- Duplicados y cita de otro paciente: creación atómica, sin solicitudes huérfanas.
DECLARE @cuenta INT=(SELECT COUNT(*) FROM laboratorio.solicitudes_examen);
SET @sql=CONCAT('EXEC laboratorio.sp_crear_solicitud @paciente_id=1,@examenes_json=N''[{"tipo_examen_id":1}]'',@cita_id=',@cita,';');
EXEC dbo.test_error @sql,50030;
SET @sql=CONCAT('EXEC laboratorio.sp_crear_solicitud @paciente_id=2,@examenes_json=N''[{"tipo_examen_id":1}]'',@cita_id=',@cita,';');
EXEC dbo.test_error @sql,50016;
IF (SELECT COUNT(*) FROM laboratorio.solicitudes_examen)<>@cuenta
    THROW 51000, 'La creacion invalida dejo una solicitud.', 1;

-- Una solicitud pagada puede cambiar de vínculo sin tocar el pago ni el importe.
SELECT @total=total FROM laboratorio.solicitudes_examen WHERE id=@sol;
EXEC pagos.sp_iniciar_pago @solicitud_id=@sol,@metodo_codigo='EFECTIVO',@idempotency_key='test-recepcion',@pago_id=@pago OUTPUT;
EXEC pagos.sp_confirmar_pago @pago_id=@pago,@estado_nuevo='APROBADO',@origen='MANUAL';
IF NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id=@cita AND estado='CONFIRMADA')
    THROW 51000, 'Pagar altero la llegada ya registrada.', 1;
SELECT * INTO #pago_antes FROM pagos.pagos WHERE id=@pago;
EXEC laboratorio.sp_vincular_cita @sol,NULL,@cita;
EXEC laboratorio.sp_vincular_cita @sol,@cita,NULL;
IF EXISTS (SELECT * FROM pagos.pagos WHERE id=@pago EXCEPT SELECT * FROM #pago_antes)
    THROW 51000, 'El vinculo modifico el pago.', 1;
IF NOT EXISTS (SELECT 1 FROM laboratorio.solicitudes_examen WHERE id=@sol AND total=@total AND estado='PAGADA')
    THROW 51000, 'El vinculo altero el cobro.', 1;

-- Primera muestra de hoy atiende la cita; el vínculo queda protegido.
SELECT @detalle=id FROM laboratorio.solicitud_detalle WHERE solicitud_id=@sol;
EXEC laboratorio.sp_registrar_muestra @detalle,1;
IF NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id=@cita AND estado='ATENDIDA')
    THROW 51000, 'La primera muestra no atendio la cita.', 1;
SET @sql=CONCAT('EXEC laboratorio.sp_vincular_cita ',@sol,',NULL,',@cita,';');
EXEC dbo.test_error @sql,50030;

-- Un análisis puede empezar antes de la cita, sin atender una cita futura.
INSERT agenda.franjas_horarias (fecha,hora_inicio,hora_fin,capacidad,ocupados)
VALUES (DATEADD(DAY,30,@hoy),'00:00:01','00:00:02',20,5);
SET @franja=SCOPE_IDENTITY();
INSERT agenda.citas (codigo,paciente_id,franja_id) VALUES ('TEST-FUTURA',1,@franja);
SET @otra=SCOPE_IDENTITY();
SET @sql=CONCAT('EXEC agenda.sp_actualizar_estado_cita ',@otra,', ''CONFIRMADA'';');
EXEC dbo.test_error @sql,50016;
SET @sql=CONCAT('EXEC agenda.sp_actualizar_estado_cita ',@otra,', ''NO_ASISTIO'';');
EXEC dbo.test_error @sql,50016;
EXEC laboratorio.sp_crear_solicitud @paciente_id=1,@examenes_json=N'[{"tipo_examen_id":1}]',@cita_id=@otra,@solicitud_id=@sol2 OUTPUT;
EXEC pagos.sp_iniciar_pago @solicitud_id=@sol2,@metodo_codigo='EFECTIVO',@idempotency_key='test-futura',@pago_id=@pago OUTPUT;
EXEC pagos.sp_confirmar_pago @pago_id=@pago,@estado_nuevo='APROBADO',@origen='MANUAL';
IF NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id=@otra AND estado='RESERVADA')
    THROW 51000, 'Pagar registro una llegada indebidamente.', 1;
SELECT @detalle=id FROM laboratorio.solicitud_detalle WHERE solicitud_id=@sol2;
EXEC laboratorio.sp_registrar_muestra @detalle,1;
IF NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id=@otra AND estado='RESERVADA')
    THROW 51000, 'Se atendio una cita futura.', 1;

-- Cancelar la cita no anula solicitudes ni pagos.
SELECT * INTO #sol_antes FROM laboratorio.solicitudes_examen WHERE id=@sol2;
SELECT * INTO #pago_cancelar FROM pagos.pagos WHERE id=@pago;
EXEC agenda.sp_cancelar_cita @otra;
IF EXISTS (SELECT * FROM laboratorio.solicitudes_examen WHERE id=@sol2 EXCEPT SELECT * FROM #sol_antes)
    THROW 51000, 'Cancelar cita altero la solicitud.', 1;
IF EXISTS (SELECT * FROM pagos.pagos WHERE id=@pago EXCEPT SELECT * FROM #pago_cancelar)
    THROW 51000, 'Cancelar cita altero el pago.', 1;

-- Inasistencia válida sin llegada, y vínculo rechazado para citas pasadas.
INSERT agenda.franjas_horarias (fecha,hora_inicio,hora_fin,capacidad,ocupados)
VALUES (DATEADD(DAY,-30,@hoy),'00:00:01','00:00:02',20,5);
SET @franja=SCOPE_IDENTITY();
INSERT agenda.citas (codigo,paciente_id,franja_id) VALUES ('TEST-PASADA',1,@franja);
SET @otra=SCOPE_IDENTITY();
SET @sql=CONCAT('EXEC laboratorio.sp_crear_solicitud @paciente_id=1,@examenes_json=N''[{"tipo_examen_id":1}]'',@cita_id=',@otra,';');
EXEC dbo.test_error @sql,50016;
EXEC agenda.sp_actualizar_estado_cita @otra,'NO_ASISTIO';
IF NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id=@otra AND estado='NO_ASISTIO')
    THROW 51000, 'No se registro la inasistencia.', 1;
PRINT 'OK: llegada gratuita, estados, vinculo explicito, atomicidad, pago independiente y muestras.';
GO
