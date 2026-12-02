/* =====================================================================
   Script 11: Una cuenta = un rol; una cédula = una cuenta de personal
   - Una cuenta tiene exactamente un rol (se cambia, no se acumula).
   - Una cédula de personal pertenece a una sola cuenta (médico,
     laboratorista o administrador). La cuenta de paciente es aparte.
   Requiere el script 10 (seguridad.administradores).
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 0) No aplicar si quedan datos que incumplen la regla (ver limpieza previa)
IF EXISTS (SELECT 1 FROM seguridad.usuario_roles GROUP BY usuario_id HAVING COUNT(*) > 1)
OR EXISTS (SELECT cedula FROM (SELECT cedula, usuario_id FROM clinica.medicos
                               UNION SELECT cedula, usuario_id FROM clinica.laboratoristas
                               UNION SELECT cedula, usuario_id FROM seguridad.administradores) p
           GROUP BY cedula HAVING COUNT(*) > 1)
BEGIN
    RAISERROR(N'Hay cuentas con varios roles o cédulas de personal en varias cuentas. Ejecuta primero la limpieza.', 16, 1);
    SET NOEXEC ON;
END
GO

-- 1) Una cuenta, un rol
IF NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE name = 'uq_usuario_roles_usuario')
    ALTER TABLE seguridad.usuario_roles ADD CONSTRAINT uq_usuario_roles_usuario UNIQUE (usuario_id);
GO

-- 2) Una cédula de personal = una sola cuenta (las fichas históricas de la MISMA cuenta sí se permiten)
CREATE OR ALTER TRIGGER clinica.trg_medicos_cedula_personal
ON clinica.medicos AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i WHERE
           EXISTS (SELECT 1 FROM clinica.laboratoristas x WITH (UPDLOCK, HOLDLOCK) WHERE x.cedula = i.cedula AND x.usuario_id <> i.usuario_id)
        OR EXISTS (SELECT 1 FROM seguridad.administradores x WITH (UPDLOCK, HOLDLOCK) WHERE x.cedula = i.cedula AND x.usuario_id <> i.usuario_id))
        THROW 50001, N'Esta cédula ya pertenece a otra cuenta de personal. Una persona solo puede tener una cuenta de personal.', 1;
END;
GO

CREATE OR ALTER TRIGGER clinica.trg_laboratoristas_cedula_personal
ON clinica.laboratoristas AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i WHERE
           EXISTS (SELECT 1 FROM clinica.medicos x WITH (UPDLOCK, HOLDLOCK) WHERE x.cedula = i.cedula AND x.usuario_id <> i.usuario_id)
        OR EXISTS (SELECT 1 FROM seguridad.administradores x WITH (UPDLOCK, HOLDLOCK) WHERE x.cedula = i.cedula AND x.usuario_id <> i.usuario_id))
        THROW 50001, N'Esta cédula ya pertenece a otra cuenta de personal. Una persona solo puede tener una cuenta de personal.', 1;
END;
GO

CREATE OR ALTER TRIGGER seguridad.trg_administradores_cedula_personal
ON seguridad.administradores AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i WHERE
           EXISTS (SELECT 1 FROM clinica.medicos x WITH (UPDLOCK, HOLDLOCK) WHERE x.cedula = i.cedula AND x.usuario_id <> i.usuario_id)
        OR EXISTS (SELECT 1 FROM clinica.laboratoristas x WITH (UPDLOCK, HOLDLOCK) WHERE x.cedula = i.cedula AND x.usuario_id <> i.usuario_id))
        THROW 50001, N'Esta cédula ya pertenece a otra cuenta de personal. Una persona solo puede tener una cuenta de personal.', 1;
END;
GO

-- 3) Cambio de rol: reemplaza el único rol de una cuenta de personal
CREATE OR ALTER PROCEDURE seguridad.sp_cambiar_rol_personal
    @usuario_id           INT,
    @rol_nuevo            VARCHAR(30),
    @especialidad_id      INT          = NULL,
    @registro_profesional VARCHAR(30)  = NULL,
    @area                 NVARCHAR(80) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        IF @rol_nuevo NOT IN ('MEDICO','LABORATORISTA','ADMIN')
            THROW 50003, N'Rol inválido para personal.', 1;

        BEGIN TRAN;
            -- Bloquea la cuenta: dos administradores no pueden cambiarla a la vez
            IF NOT EXISTS (SELECT 1 FROM seguridad.usuarios WITH (UPDLOCK, HOLDLOCK) WHERE id = @usuario_id)
                THROW 50004, N'Usuario no encontrado.', 1;

            DECLARE @rol_actual VARCHAR(30) =
                (SELECT r.codigo FROM seguridad.usuario_roles ur JOIN seguridad.roles r ON r.id = ur.rol_id
                 WHERE ur.usuario_id = @usuario_id);

            IF @rol_actual IS NULL OR @rol_actual = 'PACIENTE'
                THROW 50003, N'Solo las cuentas de personal cambian de rol. El paciente usa su propia cuenta.', 1;
            IF @rol_actual = @rol_nuevo
                THROW 50003, N'La cuenta ya tiene ese rol.', 1;

            -- Identidad de la persona, tomada de la ficha de su rol actual
            DECLARE @cedula VARCHAR(13), @nombres NVARCHAR(100), @apellidos NVARCHAR(100), @telefono VARCHAR(15);
            IF @rol_actual = 'MEDICO'
                SELECT @cedula = cedula, @nombres = nombres, @apellidos = apellidos, @telefono = telefono
                FROM clinica.medicos WHERE usuario_id = @usuario_id;
            ELSE IF @rol_actual = 'LABORATORISTA'
                SELECT @cedula = cedula, @nombres = nombres, @apellidos = apellidos, @telefono = telefono
                FROM clinica.laboratoristas WHERE usuario_id = @usuario_id;
            ELSE
                SELECT @cedula = cedula, @nombres = nombres, @apellidos = apellidos, @telefono = telefono
                FROM seguridad.administradores WHERE usuario_id = @usuario_id;

            IF @cedula IS NULL
                THROW 50003, N'La cuenta no está vinculada a una persona (cédula). Vincúlela antes de cambiar el rol.', 1;

            IF @rol_actual = 'MEDICO' AND EXISTS (
                   SELECT 1 FROM clinica.tratamientos t JOIN clinica.medicos m ON m.id = t.medico_id
                   WHERE m.usuario_id = @usuario_id AND t.estado = 'ACTIVO')
                THROW 50002, N'El médico tiene tratamientos activos. Finalícelos antes de cambiar su rol.', 1;

            IF @rol_actual = 'ADMIN' AND NOT EXISTS (
                   SELECT 1 FROM seguridad.usuario_roles ur
                   JOIN seguridad.roles r    ON r.id = ur.rol_id
                   JOIN seguridad.usuarios u ON u.id = ur.usuario_id
                   WHERE r.codigo = 'ADMIN' AND u.activo = 1 AND ur.usuario_id <> @usuario_id)
                THROW 50002, N'Debe quedar al menos un administrador activo.', 1;

            -- Ficha del rol nuevo: se reutiliza si la cuenta ya la tuvo; si no, se crea
            DECLARE @ficha_id INT;
            IF @rol_nuevo = 'MEDICO'
            BEGIN
                SELECT @ficha_id = id FROM clinica.medicos WHERE usuario_id = @usuario_id;
                IF @ficha_id IS NULL
                BEGIN
                    IF @especialidad_id IS NULL OR @registro_profesional IS NULL
                        THROW 50003, N'Para pasar a médico indique especialidad y registro profesional.', 1;
                    INSERT INTO clinica.medicos (usuario_id, cedula, nombres, apellidos, especialidad_id, registro_profesional, telefono)
                    VALUES (@usuario_id, @cedula, @nombres, @apellidos, @especialidad_id, @registro_profesional, @telefono);
                    SET @ficha_id = SCOPE_IDENTITY();
                END
            END
            ELSE IF @rol_nuevo = 'LABORATORISTA'
            BEGIN
                SELECT @ficha_id = id FROM clinica.laboratoristas WHERE usuario_id = @usuario_id;
                IF @ficha_id IS NULL
                BEGIN
                    IF @registro_profesional IS NULL
                        THROW 50003, N'Para pasar a laboratorista indique el registro profesional.', 1;
                    INSERT INTO clinica.laboratoristas (usuario_id, cedula, nombres, apellidos, registro_profesional, area, telefono)
                    VALUES (@usuario_id, @cedula, @nombres, @apellidos, @registro_profesional, @area, @telefono);
                    SET @ficha_id = SCOPE_IDENTITY();
                END
            END
            ELSE
            BEGIN
                SELECT @ficha_id = id FROM seguridad.administradores WHERE usuario_id = @usuario_id;
                IF @ficha_id IS NULL
                BEGIN
                    INSERT INTO seguridad.administradores (usuario_id, cedula, nombres, apellidos, telefono)
                    VALUES (@usuario_id, @cedula, @nombres, @apellidos, @telefono);
                    SET @ficha_id = SCOPE_IDENTITY();
                END
            END

            -- Reemplazo del rol (queda auditado por trg_usuario_roles_auditoria)
            DELETE FROM seguridad.usuario_roles WHERE usuario_id = @usuario_id;
            INSERT INTO seguridad.usuario_roles (usuario_id, rol_id)
            SELECT @usuario_id, id FROM seguridad.roles WHERE codigo = @rol_nuevo;

            -- Las sesiones abiertas tienen el rol anterior: se cierran
            UPDATE seguridad.refresh_tokens SET revocado = 1, revocado_en = SYSUTCDATETIME()
            WHERE usuario_id = @usuario_id AND revocado = 0;
        COMMIT;

        SELECT @usuario_id AS usuario_id, @rol_actual AS rol_anterior, @rol_nuevo AS rol, @ficha_id AS ficha_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

PRINT 'Script 11 completado: una cuenta = un rol; una cédula = una cuenta de personal.';
GO
SET NOEXEC OFF;
GO