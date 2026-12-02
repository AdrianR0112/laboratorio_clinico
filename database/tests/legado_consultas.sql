IF DB_NAME() NOT LIKE 'codex_consultas_test_%' THROW 51000,'Use la base aislada de consultas.',1;
SET NOCOUNT ON;
DECLARE @franja INT,@cita INT;
INSERT agenda.franjas_horarias(fecha,hora_inicio,hora_fin,capacidad,ocupados)
VALUES(CAST(dbo.fn_ahora_local() AS DATE),'00:00:01','00:00:02',5,1);
SET @franja=SCOPE_IDENTITY();
INSERT agenda.citas(codigo,paciente_id,franja_id) VALUES('LEGACY-TEST',1,@franja);
SET @cita=SCOPE_IDENTITY();
EXEC laboratorio.sp_crear_solicitud @paciente_id=1,@examenes_json=N'[{"tipo_examen_id":1}]',@cita_id=@cita;
