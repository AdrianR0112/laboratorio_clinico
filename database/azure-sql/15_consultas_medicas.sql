/* 15. Consultas médicas gratuitas; exámenes y pagos independientes.
   Ejecutar después del 14. No se asigna un médico inventado a las citas anteriores.
   Administración puede asignar las citas activas anteriores desde Agenda médica.
   Cada médico usa los horarios generales del centro, con una consulta simultánea como máximo.
   Se conserva además el cupo total del centro y una cita activa por paciente/día.
*/
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
-- Los permisos publicados en la sesión reflejan la separación de responsabilidades.
IF NOT EXISTS (SELECT 1 FROM seguridad.permisos WHERE codigo='citas:ver_agenda')
    INSERT seguridad.permisos(codigo,modulo,descripcion)
    VALUES('citas:ver_agenda','citas',N'Ver la agenda del propio médico');
DELETE rp FROM seguridad.rol_permisos rp
JOIN seguridad.roles r ON r.id=rp.rol_id
JOIN seguridad.permisos p ON p.id=rp.permiso_id
WHERE (r.codigo='LABORATORISTA' AND p.modulo='citas')
   OR (r.codigo='MEDICO' AND p.codigo='citas:ver_todas');
INSERT seguridad.rol_permisos(rol_id,permiso_id)
SELECT r.id,p.id FROM seguridad.roles r CROSS JOIN seguridad.permisos p
WHERE ((r.codigo='MEDICO' AND p.codigo IN ('citas:ver_agenda','citas:gestionar','citas:crear','citas:cancelar'))
    OR (r.codigo='ADMIN' AND p.codigo='citas:ver_agenda'))
  AND NOT EXISTS (SELECT 1 FROM seguridad.rol_permisos rp WHERE rp.rol_id=r.id AND rp.permiso_id=p.id);
GO
IF COL_LENGTH('agenda.citas','medico_id') IS NULL
    ALTER TABLE agenda.citas ADD medico_id INT NULL CONSTRAINT fk_cita_medico REFERENCES clinica.medicos(id);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='uq_cita_medico_franja' AND object_id=OBJECT_ID('agenda.citas'))
    CREATE UNIQUE INDEX uq_cita_medico_franja ON agenda.citas(medico_id,franja_id)
    WHERE medico_id IS NOT NULL AND estado IN ('RESERVADA','CONFIRMADA','ATENDIDA');
GO
DROP TRIGGER IF EXISTS laboratorio.trg_detalle_muestra_cita;
GO
CREATE OR ALTER TRIGGER agenda.trg_cita_medico_obligatorio
ON agenda.citas AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.id=i.id
               WHERE i.medico_id IS NULL AND (d.id IS NULL OR d.medico_id IS NOT NULL))
        THROW 50050, N'Una consulta nueva requiere médico; no se puede quitar el médico asignado.', 1;
END;
GO

CREATE OR ALTER VIEW agenda.vw_citas_detalle
AS
SELECT c.id AS cita_id, c.codigo, c.estado, c.motivo, c.canal, c.created_at,
       f.id AS franja_id, f.fecha, f.hora_inicio, f.hora_fin,
       p.id AS paciente_id, p.cedula, CONCAT(p.nombres, N' ', p.apellidos) AS paciente,
       p.email, p.telefono, c.cancelada_en, c.motivo_cancelacion, c.medico_id,
       CASE WHEN m.id IS NOT NULL THEN CONCAT(m.nombres,N' ',m.apellidos) END AS medico, e.nombre AS especialidad
FROM agenda.citas c
JOIN agenda.franjas_horarias f ON f.id = c.franja_id
JOIN clinica.pacientes p       ON p.id = c.paciente_id
LEFT JOIN clinica.medicos m ON m.id=c.medico_id
LEFT JOIN clinica.especialidades e ON e.id=m.especialidad_id;
GO

CREATE OR ALTER FUNCTION replicacion.fn_json_cita(@id INT)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    RETURN (
        SELECT c.id AS id_origen, CAST(c.row_ver AS BIGINT) AS version_origen,
               c.codigo, c.paciente_id, c.medico_id,
               CASE WHEN m.id IS NOT NULL THEN CONCAT(m.nombres,N' ',m.apellidos) END AS medico_nombre, e.nombre AS especialidad, p.cedula AS paciente_cedula,
               CONCAT(p.nombres, N' ', p.apellidos) AS paciente_nombre,
               f.fecha, f.hora_inicio, f.hora_fin, c.estado, c.motivo, c.canal,
               c.cancelada_en, c.motivo_cancelacion, c.created_at, c.updated_at
        FROM agenda.citas c
        JOIN agenda.franjas_horarias f ON f.id = c.franja_id
        JOIN clinica.pacientes p       ON p.id = c.paciente_id
        LEFT JOIN clinica.medicos m ON m.id=c.medico_id
        LEFT JOIN clinica.especialidades e ON e.id=m.especialidad_id
        WHERE c.id = @id
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
    );
END;
GO


CREATE OR ALTER PROCEDURE agenda.sp_reservar_cita
    @paciente_id INT,
    @franja_id   INT,
    @motivo      NVARCHAR(300) = NULL,
    @canal       VARCHAR(15)   = 'WEB_FLUTTER',
    @cita_id     INT           = NULL OUTPUT,
    @codigo      VARCHAR(20)   = NULL OUTPUT,
    @medico_id INT = NULL,
    @espera_prueba CHAR(8)     = NULL      -- SOLO pruebas de concurrencia (Fase VI): retardo tras tomar el bloqueo
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @capacidad SMALLINT, @ocupados SMALLINT, @estado VARCHAR(12), @fecha DATE, @hora TIME(0), @fin TIME(0), @n BIGINT,
            @recurso NVARCHAR(255), @bloqueo INT;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.pacientes WHERE id = @paciente_id AND activo = 1)
            THROW 50014, N'El paciente no existe o está inactivo.', 1;

        IF NOT EXISTS (SELECT 1 FROM clinica.medicos m JOIN seguridad.usuarios u ON u.id=m.usuario_id
                       WHERE m.id=@medico_id AND m.activo=1 AND u.activo=1)
            THROW 50050, N'Seleccione un médico activo para la consulta.', 1;
        SELECT @fecha=fecha FROM agenda.franjas_horarias WHERE id=@franja_id;
        BEGIN TRAN;
            SET @recurso=CONCAT(N'agenda:consultas:',CONVERT(CHAR(10),@fecha,23));
            EXEC @bloqueo=sys.sp_getapplock @Resource=@recurso,@LockMode='Exclusive',
                 @LockOwner='Transaction',@LockTimeout=10000;
            IF @bloqueo<0 THROW 50020, N'Otra reserva está en curso. Intente nuevamente.', 1;
            SELECT @capacidad = capacidad, @ocupados = ocupados, @estado = estado,
                   @fecha = fecha, @hora = hora_inicio, @fin = hora_fin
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
            IF EXISTS (SELECT 1 FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id=c.franja_id
                       WHERE c.medico_id=@medico_id AND f.fecha=@fecha AND f.hora_inicio<@fin AND f.hora_fin>@hora
                         AND c.estado IN ('RESERVADA','CONFIRMADA','ATENDIDA'))
                THROW 50010, N'El médico ya tiene una consulta en ese horario.', 1;
            IF @ocupados >= @capacidad
                THROW 50010, N'La franja horaria ya no tiene cupos disponibles.', 1;

            UPDATE agenda.franjas_horarias
            SET ocupados   = ocupados + 1,
                estado     = CASE WHEN ocupados + 1 >= capacidad THEN 'LLENA' ELSE 'DISPONIBLE' END,
                updated_at = SYSUTCDATETIME()
            WHERE id = @franja_id;

            SET @n = NEXT VALUE FOR agenda.seq_cita;
            SET @codigo = CONCAT('CIT-', RIGHT(CONCAT('000000', @n), 6));

            INSERT INTO agenda.citas (codigo, paciente_id, franja_id, estado, motivo, canal, medico_id)
            VALUES (@codigo, @paciente_id, @franja_id, 'RESERVADA', @motivo, @canal, @medico_id);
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


CREATE OR ALTER PROCEDURE agenda.sp_actualizar_estado_cita
    @cita_id INT, @estado_nuevo VARCHAR(12), @row_ver BINARY(8)=NULL, @medico_id INT=NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @rv BINARY(8), @fecha DATE, @hora TIME(0), @asignado INT,
            @ahora DATETIME2(0)=dbo.fn_ahora_local(), @recurso NVARCHAR(255), @bloqueo INT;
    BEGIN TRY
        SELECT @fecha=f.fecha FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id=c.franja_id WHERE c.id=@cita_id;
        BEGIN TRAN;
        SET @recurso=CONCAT(N'agenda:consultas:',CONVERT(CHAR(10),@fecha,23));
        EXEC @bloqueo=sys.sp_getapplock @Resource=@recurso,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
        IF @bloqueo<0 THROW 50020, N'Otra operación de agenda está en curso.', 1;
        SELECT @estado=c.estado,@rv=c.row_ver,@asignado=c.medico_id,@fecha=f.fecha,@hora=f.hora_inicio
        FROM agenda.citas c WITH(UPDLOCK,ROWLOCK) JOIN agenda.franjas_horarias f ON f.id=c.franja_id
        WHERE c.id=@cita_id;
        IF @estado IS NULL OR @medico_id IS NULL OR @asignado IS NULL OR @asignado<>@medico_id
            THROW 50015, N'Consulta no encontrada para este médico.', 1;
        IF NOT EXISTS (SELECT 1 FROM clinica.medicos m JOIN seguridad.usuarios u ON u.id=m.usuario_id
                       WHERE m.id=@medico_id AND m.activo=1 AND u.activo=1)
            THROW 50050, N'El médico no está activo.', 1;
        IF @row_ver IS NULL OR @row_ver<>@rv THROW 50020, N'Consulte la versión vigente de la cita.', 1;
        IF NOT ((@estado='RESERVADA' AND @estado_nuevo IN ('CONFIRMADA','NO_ASISTIO'))
             OR (@estado='CONFIRMADA' AND @estado_nuevo='ATENDIDA'))
            THROW 50016, N'Transición de consulta no permitida.', 1;
        IF @estado_nuevo IN ('CONFIRMADA','ATENDIDA') AND @fecha<>CAST(@ahora AS DATE)
            THROW 50016, N'La consulta solo se inicia y finaliza el día programado.', 1;
        IF @estado_nuevo='NO_ASISTIO' AND DATEADD(SECOND,DATEDIFF(SECOND,CAST('00:00:00' AS TIME),@hora),CAST(@fecha AS DATETIME2))>=@ahora
            THROW 50016, N'Solo puede registrar inasistencia después de la hora de la cita.', 1;
        UPDATE agenda.citas SET estado=@estado_nuevo,updated_at=SYSUTCDATETIME() WHERE id=@cita_id;
        COMMIT;
        SELECT @cita_id AS cita_id,@estado_nuevo AS estado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE agenda.sp_asignar_medico_cita
    @cita_id INT, @medico_id INT, @row_ver BINARY(8)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @fecha DATE,@hora TIME(0),@fin TIME(0),@estado VARCHAR(12),@rv BINARY(8),@actual INT,
            @recurso NVARCHAR(255),@bloqueo INT;
    BEGIN TRY
        SELECT @fecha=f.fecha FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id=c.franja_id WHERE c.id=@cita_id;
        BEGIN TRAN;
        SET @recurso=CONCAT(N'agenda:consultas:',CONVERT(CHAR(10),@fecha,23));
        EXEC @bloqueo=sys.sp_getapplock @Resource=@recurso,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
        IF @bloqueo<0 THROW 50020, N'Otra reserva está en curso.', 1;
        SELECT @fecha=f.fecha,@hora=f.hora_inicio,@fin=f.hora_fin,@estado=c.estado,@rv=c.row_ver,@actual=c.medico_id
        FROM agenda.citas c WITH(UPDLOCK,ROWLOCK) JOIN agenda.franjas_horarias f ON f.id=c.franja_id WHERE c.id=@cita_id;
        IF @estado IS NULL THROW 50015, N'Cita no encontrada.', 1;
        IF @row_ver IS NULL OR @rv<>@row_ver THROW 50020, N'La cita cambió. Consulte de nuevo.', 1;
        IF @fecha<CAST(dbo.fn_ahora_local() AS DATE) OR NOT (@estado='RESERVADA' OR (@estado='CONFIRMADA' AND @actual IS NULL))
            THROW 50016, N'Solo se asignan consultas pendientes de hoy o futuras.', 1;
        IF NOT EXISTS (SELECT 1 FROM clinica.medicos m JOIN seguridad.usuarios u ON u.id=m.usuario_id
                       WHERE m.id=@medico_id AND m.activo=1 AND u.activo=1)
            THROW 50050, N'Seleccione un médico activo.', 1;
        IF EXISTS (SELECT 1 FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id=c.franja_id
                   WHERE c.id<>@cita_id AND c.medico_id=@medico_id AND f.fecha=@fecha
                   AND f.hora_inicio<@fin AND f.hora_fin>@hora AND c.estado IN ('RESERVADA','CONFIRMADA','ATENDIDA'))
            THROW 50010, N'El médico ya tiene una consulta en ese horario.', 1;
        UPDATE agenda.citas SET medico_id=@medico_id,updated_at=SYSUTCDATETIME() WHERE id=@cita_id;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Se conserva la columna cita_id de solicitudes únicamente para el historial.
CREATE OR ALTER PROCEDURE laboratorio.sp_vincular_cita
    @solicitud_id INT, @cita_id INT=NULL, @cita_anterior_id INT=NULL
AS
BEGIN
    THROW 50016, N'Las solicitudes de exámenes son independientes de las citas médicas.', 1;
END;
GO

CREATE OR ALTER PROCEDURE agenda.sp_cancelar_cita
    @cita_id  INT,
    @motivo   NVARCHAR(300) = NULL,
    @row_ver  BINARY(8)     = NULL,
    @medico_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @franja_id INT, @rv BINARY(8), @paciente_id INT, @codigo VARCHAR(20),
            @fecha DATE, @recurso NVARCHAR(255), @bloqueo INT;
    BEGIN TRY
        SELECT @fecha=f.fecha FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id=c.franja_id WHERE c.id=@cita_id;
        BEGIN TRAN;
            SET @recurso=CONCAT(N'agenda:consultas:',CONVERT(CHAR(10),@fecha,23));
            EXEC @bloqueo=sys.sp_getapplock @Resource=@recurso,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
            IF @bloqueo<0 THROW 50020, N'Otra operación de agenda está en curso.', 1;
            SELECT @estado = estado, @franja_id = franja_id, @rv = row_ver, @paciente_id = paciente_id, @codigo = codigo
            FROM agenda.citas WITH (UPDLOCK, ROWLOCK)
            WHERE id = @cita_id;

            IF @estado IS NULL THROW 50015, N'Cita no encontrada.', 1;
            IF @medico_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id=@cita_id AND medico_id=@medico_id)
                THROW 50015, N'Cita no encontrada para este médico.', 1;
            IF @row_ver IS NOT NULL AND @row_ver <> @rv
                THROW 50020, N'La cita fue modificada por otro usuario. Recargue e intente nuevamente.', 1;
            IF @estado NOT IN ('RESERVADA','CONFIRMADA')
                THROW 50016, N'Solo se pueden cancelar citas reservadas o confirmadas.', 1;

            -- El bloqueo por día serializa reserva, asignación, atención y cancelación.
            UPDATE agenda.franjas_horarias WITH (ROWLOCK)
            SET ocupados = ocupados - 1,
                estado   = CASE WHEN estado = 'LLENA' THEN 'DISPONIBLE' ELSE estado END,
                updated_at = SYSUTCDATETIME()
            WHERE id = @franja_id;

            UPDATE agenda.citas
            SET estado = 'CANCELADA', cancelada_en = SYSUTCDATETIME(),
                motivo_cancelacion = @motivo, updated_at = SYSUTCDATETIME()
            WHERE id = @cita_id;
        COMMIT;

        SELECT @cita_id AS cita_id, @codigo AS codigo, 'CANCELADA' AS estado;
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
        IF @cita_id IS NOT NULL
            THROW 50016, N'Los exámenes se solicitan sin vincular una cita médica.', 1;

        SELECT @subtotal = SUM(t.precio) FROM @ex e JOIN laboratorio.tipos_examen t ON t.id = e.tipo_examen_id;
        IF @descuento < 0 OR @descuento > @subtotal THROW 50024, N'Descuento inválido.', 1;

        BEGIN TRAN;
            SET @n = NEXT VALUE FOR laboratorio.seq_solicitud;
            SET @codigo = CONCAT('SOL-', RIGHT(CONCAT('000000', @n), 6));

            INSERT INTO laboratorio.solicitudes_examen (codigo, paciente_id, medico_solicitante_id, cita_id,
                                                        prioridad, observaciones)
            VALUES (@codigo, @paciente_id, @medico_solicitante_id, @cita_id, @prioridad, @observaciones);
            SET @solicitud_id = SCOPE_IDENTITY();

            INSERT INTO laboratorio.solicitud_detalle (solicitud_id, tipo_examen_id, precio_unitario)
            SELECT @solicitud_id, t.id, t.precio
            FROM @ex e JOIN laboratorio.tipos_examen t ON t.id = e.tipo_examen_id;

            UPDATE laboratorio.solicitudes_examen
            SET subtotal = @subtotal, descuento = @descuento, total = @subtotal - @descuento,
                updated_at = SYSUTCDATETIME()
            WHERE id = @solicitud_id;
        COMMIT;

        SELECT @solicitud_id AS solicitud_id, @codigo AS codigo, @subtotal - @descuento AS total, 'PENDIENTE_PAGO' AS estado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO


-- Solo demostración de concurrencia; no se llama desde la API.
CREATE OR ALTER PROCEDURE agenda.sp_reservar_cita_sin_control
    @paciente_id INT,
    @franja_id   INT,
    @espera      CHAR(8) = '00:00:03',
    @medico_id INT = NULL,
    @cita_id     INT     = NULL OUTPUT,
    @codigo      VARCHAR(20) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @capacidad SMALLINT, @ocupados SMALLINT, @n BIGINT;

    SELECT @capacidad = capacidad, @ocupados = ocupados
    FROM agenda.franjas_horarias
    WHERE id = @franja_id;

    IF @ocupados >= @capacidad
        THROW 50010, N'La franja horaria ya no tiene cupos disponibles.', 1;

    WAITFOR DELAY @espera;   -- simula latencia de red/procesamiento entre lectura y escritura

    UPDATE agenda.franjas_horarias
    SET ocupados = @ocupados + 1,          -- valor leído antes: se pierde la actualización concurrente
        estado   = CASE WHEN @ocupados + 1 >= capacidad THEN 'LLENA' ELSE 'DISPONIBLE' END
    WHERE id = @franja_id;

    SET @n = NEXT VALUE FOR agenda.seq_cita;
    SET @codigo = CONCAT('CIT-', RIGHT(CONCAT('000000', @n), 6));
    INSERT INTO agenda.citas (codigo, paciente_id, franja_id, estado, motivo, canal, medico_id)
    VALUES (@codigo, @paciente_id, @franja_id, 'RESERVADA', N'Prueba sin control de concurrencia', 'ANGULAR', @medico_id);
    SET @cita_id = SCOPE_IDENTITY();

    SELECT @cita_id AS cita_id, @codigo AS codigo;
END;
GO


PRINT 'Script 15 completado: consultas médicas gratuitas e independientes de los exámenes.';
GO
