/* =====================================================================
   12. Edición y eliminación de tratamientos

   Reglas (también se validan en la API):
     - Solo el médico que registró el tratamiento puede editarlo, eliminarlo o registrarle controles de
       seguimiento. Los demás médicos solo lo consultan.
     - Editar: solo mientras el tratamiento está ACTIVO. Reemplaza diagnóstico, CIE-10, plan, fecha de fin y
       la lista completa de medicamentos.
     - Eliminar: solo si está ACTIVO y no tiene controles de seguimiento (tratamiento registrado por error).
       Si ya tiene controles, se debe suspender o finalizar con un seguimiento.
     - Ambos usan control optimista: @row_ver debe coincidir con el ETag que tenía el cliente.
   La auditoría (trg_tratamientos_auditoria) registra UPDATE y DELETE. La eliminación se replica:
   Supabase borra el registro (operación 'D') y MongoDB conserva el evento.

   Se puede ejecutar más de una vez (CREATE OR ALTER).
   ===================================================================== */

-- 1) La réplica también debe enterarse de las eliminaciones
CREATE OR ALTER TRIGGER clinica.trg_tratamientos_outbox
ON clinica.tratamientos AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'TRATAMIENTO', i.id, CASE WHEN d.id IS NULL THEN 'I' ELSE 'U' END,
           replicacion.fn_json_tratamiento(i.id), CAST(i.row_ver AS BIGINT)
    FROM inserted i
    LEFT JOIN deleted d ON d.id = i.id;

    INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
    SELECT 'TRATAMIENTO', d.id, 'D',
           (SELECT d.id AS id_origen, CAST(d.row_ver AS BIGINT) AS version_origen, d.paciente_id, d.medico_id,
                   CAST(1 AS BIT) AS eliminado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           CAST(d.row_ver AS BIGINT)
    FROM deleted d
    WHERE NOT EXISTS (SELECT 1 FROM inserted i WHERE i.id = d.id);
END;
GO

-- 2) Editar
CREATE OR ALTER PROCEDURE clinica.sp_actualizar_tratamiento
    @tratamiento_id    INT,
    @medico_id         INT,
    @row_ver           BINARY(8),
    @diagnostico       NVARCHAR(300),
    @cie10             VARCHAR(10)    = NULL,
    @descripcion       NVARCHAR(2000) = NULL,
    @fecha_fin         DATE           = NULL,
    @indicaciones_json NVARCHAR(MAX)  = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @autor INT, @rv BINARY(8), @inicio DATE;
    BEGIN TRY
        IF @indicaciones_json IS NOT NULL AND ISJSON(@indicaciones_json) <> 1
            THROW 50021, N'Formato JSON de indicaciones inválido.', 1;

        BEGIN TRAN;
            SELECT @estado = estado, @autor = medico_id, @rv = row_ver, @inicio = fecha_inicio
            FROM clinica.tratamientos WITH (UPDLOCK, ROWLOCK) WHERE id = @tratamiento_id;
            IF @estado IS NULL THROW 50004, N'Tratamiento no encontrado.', 1;
            IF @autor <> @medico_id THROW 50003, N'Solo el médico que registró el tratamiento puede editarlo.', 1;
            IF @row_ver IS NULL OR @rv <> @row_ver THROW 50020, N'El tratamiento fue modificado por otro usuario. Recargue e intente nuevamente.', 1;
            IF @estado <> 'ACTIVO' THROW 50002, N'Solo se puede editar un tratamiento activo.', 1;
            IF @fecha_fin IS NOT NULL AND @fecha_fin < @inicio
                THROW 50003, N'La fecha de fin no puede ser anterior al inicio del tratamiento.', 1;

            -- Primero los medicamentos y al final el tratamiento: el último evento de réplica lleva la versión
            -- más nueva (ROWVERSION) con todos los datos ya actualizados.
            DELETE FROM clinica.tratamiento_indicaciones WHERE tratamiento_id = @tratamiento_id;
            IF @indicaciones_json IS NOT NULL
                INSERT INTO clinica.tratamiento_indicaciones (tratamiento_id, medicamento, dosis, frecuencia, duracion_dias, via, indicaciones)
                SELECT @tratamiento_id, j.medicamento, j.dosis, j.frecuencia, j.duracion_dias, COALESCE(j.via, 'ORAL'), j.indicaciones
                FROM OPENJSON(@indicaciones_json)
                     WITH (medicamento NVARCHAR(150) '$.medicamento', dosis NVARCHAR(60) '$.dosis',
                           frecuencia NVARCHAR(60) '$.frecuencia', duracion_dias SMALLINT '$.duracion_dias',
                           via VARCHAR(20) '$.via', indicaciones NVARCHAR(500) '$.indicaciones') j;

            UPDATE clinica.tratamientos
            SET diagnostico = @diagnostico, cie10 = @cie10, descripcion = @descripcion, fecha_fin = @fecha_fin,
                updated_at = SYSUTCDATETIME()
            WHERE id = @tratamiento_id;
        COMMIT;
        SELECT @tratamiento_id AS tratamiento_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- 3) Eliminar (solo un tratamiento activo y sin controles)
CREATE OR ALTER PROCEDURE clinica.sp_eliminar_tratamiento
    @tratamiento_id INT,
    @medico_id      INT,
    @row_ver        BINARY(8)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @autor INT, @rv BINARY(8);
    BEGIN TRY
        BEGIN TRAN;
            SELECT @estado = estado, @autor = medico_id, @rv = row_ver
            FROM clinica.tratamientos WITH (UPDLOCK, HOLDLOCK) WHERE id = @tratamiento_id;
            IF @estado IS NULL THROW 50004, N'Tratamiento no encontrado.', 1;
            IF @autor <> @medico_id THROW 50003, N'Solo el médico que registró el tratamiento puede eliminarlo.', 1;
            IF @row_ver IS NULL OR @rv <> @row_ver THROW 50020, N'El tratamiento fue modificado por otro usuario. Recargue e intente nuevamente.', 1;
            IF @estado <> 'ACTIVO' THROW 50002, N'Solo se puede eliminar un tratamiento activo.', 1;
            IF EXISTS (SELECT 1 FROM clinica.seguimientos_tratamiento WITH (UPDLOCK, HOLDLOCK) WHERE tratamiento_id = @tratamiento_id)
                THROW 50002, N'El tratamiento ya tiene controles de seguimiento. Suspéndalo o finalícelo en lugar de eliminarlo.', 1;

            -- Medicamentos primero (su evento de réplica es una actualización) y el tratamiento al final:
            -- así el evento 'D' es el último de la cola y Supabase no vuelve a crear el registro.
            DELETE FROM clinica.tratamiento_indicaciones WHERE tratamiento_id = @tratamiento_id;
            DELETE FROM clinica.tratamientos WHERE id = @tratamiento_id;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- 4) Seguimiento: solo el médico que registró el tratamiento (los demás médicos solo consultan)
CREATE OR ALTER PROCEDURE clinica.sp_registrar_seguimiento
    @tratamiento_id INT,
    @medico_id      INT,
    @nota           NVARCHAR(2000),
    @evolucion      VARCHAR(12),
    @nuevo_estado   VARCHAR(12) = NULL     -- ACTIVO / FINALIZADO / SUSPENDIDO
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @autor INT;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.medicos WHERE id = @medico_id AND activo = 1)
            THROW 50050, N'Médico inválido.', 1;

        BEGIN TRAN;
            SELECT @estado = estado, @autor = medico_id
            FROM clinica.tratamientos WITH (UPDLOCK, ROWLOCK) WHERE id = @tratamiento_id;
            IF @estado IS NULL THROW 50050, N'Tratamiento no encontrado.', 1;
            IF @autor <> @medico_id
                THROW 50003, N'Solo el médico que registró el tratamiento puede registrar controles de seguimiento.', 1;
            IF @estado <> 'ACTIVO' THROW 50050, N'El tratamiento no está activo.', 1;

            INSERT INTO clinica.seguimientos_tratamiento (tratamiento_id, medico_id, nota, evolucion)
            VALUES (@tratamiento_id, @medico_id, @nota, @evolucion);

            IF @evolucion = 'ALTA' SET @nuevo_estado = 'FINALIZADO';
            IF @nuevo_estado IS NOT NULL AND @nuevo_estado <> @estado
                UPDATE clinica.tratamientos
                SET estado = @nuevo_estado,
                    fecha_fin = CASE WHEN @nuevo_estado = 'FINALIZADO'
                                     THEN COALESCE(fecha_fin, CAST(dbo.fn_ahora_local() AS DATE)) ELSE fecha_fin END,
                    updated_at = SYSUTCDATETIME()
                WHERE id = @tratamiento_id;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

PRINT 'Script 12 completado: edición, eliminación y seguimiento de tratamientos solo por su médico.';
GO
