IF DB_NAME() NOT LIKE 'codex_consultas_test_%' THROW 51000,'Use una base aislada codex_consultas_test_*.',1;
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
        IF ERROR_NUMBER()=@esperado RETURN;
        THROW;
    END CATCH;
    THROW 51000,'No se produjo el error esperado.',1;
END;
GO
DECLARE @cita INT=(SELECT id FROM agenda.citas WHERE codigo='LEGACY-TEST'),@rv BINARY(8),@sql NVARCHAR(MAX),
        @sol INT=(SELECT id FROM laboratorio.solicitudes_examen WHERE cita_id=(SELECT id FROM agenda.citas WHERE codigo='LEGACY-TEST')),
        @detalle INT,@pago INT,@franja INT,@otra INT,@hoy DATE=CAST(dbo.fn_ahora_local() AS DATE);
IF EXISTS(SELECT 1 FROM agenda.citas WHERE id=@cita AND medico_id IS NOT NULL)
    THROW 51000,'La migracion invento un medico para el historial.',1;
SELECT @rv=row_ver FROM agenda.citas WHERE id=@cita;
EXEC agenda.sp_asignar_medico_cita @cita,1,@rv;

-- Pagar y tomar muestras de una solicitud histórica vinculada no atienden la consulta.
EXEC pagos.sp_iniciar_pago @solicitud_id=@sol,@metodo_codigo='EFECTIVO',@idempotency_key='consultas-test',@pago_id=@pago OUTPUT;
EXEC pagos.sp_confirmar_pago @pago_id=@pago,@estado_nuevo='APROBADO',@origen='MANUAL';
SELECT @detalle=id FROM laboratorio.solicitud_detalle WHERE solicitud_id=@sol;
EXEC laboratorio.sp_registrar_muestra @detalle,1;
IF NOT EXISTS(SELECT 1 FROM agenda.citas WHERE id=@cita AND estado='RESERVADA')
    THROW 51000,'El laboratorio modifico la consulta.',1;
SELECT * INTO #pagos FROM pagos.pagos;
SELECT * INTO #solicitudes FROM laboratorio.solicitudes_examen;

-- Solo el médico asignado, con versión vigente, puede iniciar y finalizar hoy.
SET @sql=CONCAT('DECLARE @v BINARY(8)=(SELECT row_ver FROM agenda.citas WHERE id=',@cita,'); EXEC agenda.sp_actualizar_estado_cita ',@cita,',''CONFIRMADA'',@v,2;');
EXEC dbo.test_error @sql,50015;
SET @sql=CONCAT('DECLARE @v BINARY(8)=(SELECT row_ver FROM agenda.citas WHERE id=',@cita,'); EXEC agenda.sp_actualizar_estado_cita ',@cita,',''ATENDIDA'',@v,1;');
EXEC dbo.test_error @sql,50016;
SELECT @rv=row_ver FROM agenda.citas WHERE id=@cita;
EXEC agenda.sp_actualizar_estado_cita @cita,'CONFIRMADA',@rv,1;
SET @sql=CONCAT('EXEC agenda.sp_actualizar_estado_cita ',@cita,',''ATENDIDA'',0x',CONVERT(VARCHAR(16),@rv,2),',1;');
EXEC dbo.test_error @sql,50020;
SET @sql=CONCAT('DECLARE @v BINARY(8)=(SELECT row_ver FROM agenda.citas WHERE id=',@cita,'); EXEC agenda.sp_actualizar_estado_cita ',@cita,',''NO_ASISTIO'',@v,1;');
EXEC dbo.test_error @sql,50016;
SELECT @rv=row_ver FROM agenda.citas WHERE id=@cita;
EXEC agenda.sp_actualizar_estado_cita @cita,'ATENDIDA',@rv,1;
IF NOT EXISTS(SELECT 1 FROM agenda.citas WHERE id=@cita AND estado='ATENDIDA') THROW 51000,'No finalizo la consulta.',1;
IF EXISTS(SELECT * FROM pagos.pagos EXCEPT SELECT * FROM #pagos) OR EXISTS(SELECT * FROM laboratorio.solicitudes_examen EXCEPT SELECT * FROM #solicitudes)
    THROW 51000,'La consulta altero examenes o cobros.',1;

-- Reserva: médico requerido, agenda individual, cupo global y paciente sin duplicados.
INSERT agenda.franjas_horarias(fecha,hora_inicio,hora_fin,capacidad) VALUES(DATEADD(DAY,1,@hoy),'08:00','08:30',5);
SET @franja=SCOPE_IDENTITY();
SET @sql=CONCAT('EXEC agenda.sp_reservar_cita @paciente_id=2,@franja_id=',@franja,';');
EXEC dbo.test_error @sql,50050;
EXEC agenda.sp_reservar_cita @paciente_id=2,@franja_id=@franja,@medico_id=1,@cita_id=@otra OUTPUT;
SET @sql=CONCAT('EXEC agenda.sp_reservar_cita @paciente_id=3,@franja_id=',@franja,',@medico_id=1;');
EXEC dbo.test_error @sql,50010;
EXEC agenda.sp_reservar_cita @paciente_id=3,@franja_id=@franja,@medico_id=2;
SET @sql=CONCAT('EXEC agenda.sp_reservar_cita @paciente_id=2,@franja_id=',@franja,',@medico_id=3;');
EXEC dbo.test_error @sql,50012;
IF (SELECT ocupados FROM agenda.franjas_horarias WHERE id=@franja)<>2 THROW 51000,'Se consumio cupo por una reserva rechazada.',1;
SET @sql=CONCAT('DECLARE @v BINARY(8)=(SELECT row_ver FROM agenda.citas WHERE id=',@otra,'); EXEC agenda.sp_actualizar_estado_cita ',@otra,',''CONFIRMADA'',@v,1;');
EXEC dbo.test_error @sql,50016;
SET @sql=CONCAT('DECLARE @v BINARY(8)=(SELECT row_ver FROM agenda.citas WHERE id=',@otra,'); EXEC agenda.sp_asignar_medico_cita ',@otra,',2,@v;');
EXEC dbo.test_error @sql,50010;
SET @sql=CONCAT('EXEC agenda.sp_cancelar_cita @cita_id=',@otra,',@medico_id=2;');
EXEC dbo.test_error @sql,50015;
EXEC agenda.sp_cancelar_cita @cita_id=@otra,@medico_id=1;
EXEC agenda.sp_reservar_cita @paciente_id=4,@franja_id=@franja,@medico_id=1;
-- Se rechaza también un horario parcialmente solapado del mismo médico.
INSERT agenda.franjas_horarias(fecha,hora_inicio,hora_fin,capacidad) VALUES(DATEADD(DAY,1,@hoy),'08:15','08:45',5);
SET @franja=SCOPE_IDENTITY();
SET @sql=CONCAT('EXEC agenda.sp_reservar_cita @paciente_id=5,@franja_id=',@franja,',@medico_id=1;');
EXEC dbo.test_error @sql,50010;
EXEC laboratorio.sp_crear_solicitud @paciente_id=6,@examenes_json=N'[{"tipo_examen_id":1}]',@solicitud_id=@sol OUTPUT;
IF EXISTS(SELECT 1 FROM laboratorio.solicitudes_examen WHERE id=@sol AND cita_id IS NOT NULL) THROW 51000,'Solicitud vinculada implicitamente.',1;
SET @sql=CONCAT('EXEC laboratorio.sp_crear_solicitud @paciente_id=1,@examenes_json=N''[{"tipo_examen_id":1}]'',@cita_id=',@cita,';');
EXEC dbo.test_error @sql,50016;
IF JSON_VALUE(replicacion.fn_json_cita(@cita),'$.medico_id')<>'1' THROW 51000,'Falta medico en el evento replicado.',1;
IF EXISTS (SELECT 1 FROM seguridad.rol_permisos rp JOIN seguridad.roles r ON r.id=rp.rol_id
           JOIN seguridad.permisos p ON p.id=rp.permiso_id WHERE r.codigo='LABORATORISTA' AND p.modulo='citas')
    THROW 51000,'El laboratorista conserva permisos de citas.',1;
PRINT 'OK: propietario, version, agenda por medico, muestras/pagos independientes, cancelacion y solapamientos.';
GO
