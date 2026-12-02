/* =====================================================================
   Script 10: Ficha de administrador y vínculo de cuentas por persona
   Permite detectar que dos cuentas (p. ej. administrador y médico)
   pertenecen a la misma persona, comparando la cédula de sus fichas.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1) Ficha de administrador (igual que médicos y laboratoristas)
IF OBJECT_ID(N'seguridad.administradores', N'U') IS NULL
CREATE TABLE seguridad.administradores (
    id          INT IDENTITY(1,1) NOT NULL,
    usuario_id  INT            NOT NULL,
    cedula      VARCHAR(13)    NOT NULL,
    nombres     NVARCHAR(100)  NOT NULL,
    apellidos   NVARCHAR(100)  NOT NULL,
    telefono    VARCHAR(15)    NULL,
    created_at  DATETIME2(0)   NOT NULL CONSTRAINT df_adm_created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT pk_administradores        PRIMARY KEY (id),
    CONSTRAINT uq_administradores_usuario UNIQUE (usuario_id),
    CONSTRAINT uq_administradores_cedula  UNIQUE (cedula),   -- una persona, una cuenta administrativa
    CONSTRAINT fk_adm_usuario FOREIGN KEY (usuario_id) REFERENCES seguridad.usuarios(id),
    CONSTRAINT ck_adm_cedula  CHECK (cedula NOT LIKE '%[^0-9]%' AND LEN(cedula) IN (10, 13))
);
GO

-- 2) Auditoría de la nueva tabla (mismo patrón que clinica.trg_pacientes_auditoria)
CREATE OR ALTER TRIGGER seguridad.trg_administradores_auditoria
ON seguridad.administradores AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT INTO auditoria.auditoria_cambios (tabla, registro_id, accion, usuario_app, instancia_api, valores_antes, valores_despues)
    SELECT 'seguridad.administradores', COALESCE(i.id, d.id),
           CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'U' WHEN i.id IS NOT NULL THEN 'I' ELSE 'D' END,
           CAST(SESSION_CONTEXT(N'usuario_id') AS NVARCHAR(100)), CAST(SESSION_CONTEXT(N'instancia') AS VARCHAR(30)),
           (SELECT x.* FROM deleted  x WHERE x.id = d.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.id = i.id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.id = i.id;
END;
GO

-- 3) Usuarios con roles: ahora el administrador también muestra su nombre
CREATE OR ALTER VIEW seguridad.vw_usuarios_roles
AS
SELECT u.id AS usuario_id, u.email, u.activo, u.email_verificado, u.bloqueado_hasta, u.ultimo_acceso,
       (SELECT STRING_AGG(r.codigo, ',') FROM seguridad.usuario_roles ur
         JOIN seguridad.roles r ON r.id = ur.rol_id WHERE ur.usuario_id = u.id) AS roles,
       p.id AS paciente_id, m.id AS medico_id, l.id AS laboratorista_id, ad.id AS administrador_id,
       CASE WHEN p.id  IS NOT NULL THEN CONCAT(p.nombres,  N' ', p.apellidos)
            WHEN m.id  IS NOT NULL THEN CONCAT(m.nombres,  N' ', m.apellidos)
            WHEN l.id  IS NOT NULL THEN CONCAT(l.nombres,  N' ', l.apellidos)
            WHEN ad.id IS NOT NULL THEN CONCAT(ad.nombres, N' ', ad.apellidos)
            ELSE u.email END AS nombre_completo
FROM seguridad.usuarios u
LEFT JOIN clinica.pacientes p          ON p.usuario_id  = u.id
LEFT JOIN clinica.medicos m            ON m.usuario_id  = u.id
LEFT JOIN clinica.laboratoristas l     ON l.usuario_id  = u.id
LEFT JOIN seguridad.administradores ad ON ad.usuario_id = u.id;
GO

-- 4) Identidad por cuenta: misma cédula en varias cuentas = misma persona
CREATE OR ALTER VIEW seguridad.vw_identidad_cuentas
AS
WITH fichas AS (
    SELECT usuario_id, cedula, CONCAT(nombres, N' ', apellidos) AS nombre FROM clinica.pacientes WHERE usuario_id IS NOT NULL
    UNION
    SELECT usuario_id, cedula, CONCAT(nombres, N' ', apellidos) FROM clinica.medicos
    UNION
    SELECT usuario_id, cedula, CONCAT(nombres, N' ', apellidos) FROM clinica.laboratoristas
    UNION
    SELECT usuario_id, cedula, CONCAT(nombres, N' ', apellidos) FROM seguridad.administradores
),
personas AS (
    SELECT usuario_id, cedula, MIN(nombre) AS nombre FROM fichas GROUP BY usuario_id, cedula
)
SELECT p.usuario_id, u.email, p.cedula, p.nombre AS nombre_persona,
       (SELECT COUNT(DISTINCT p2.usuario_id) FROM personas p2 WHERE p2.cedula = p.cedula) AS cuentas_persona,
       (SELECT STRING_AGG(u2.email, N', ')
          FROM (SELECT DISTINCT p2.usuario_id FROM personas p2
                 WHERE p2.cedula = p.cedula AND p2.usuario_id <> p.usuario_id) o
          JOIN seguridad.usuarios u2 ON u2.id = o.usuario_id) AS otras_cuentas
FROM personas p
JOIN seguridad.usuarios u ON u.id = p.usuario_id;
GO

-- 5) Alta de personal: el administrador ahora guarda su ficha
CREATE OR ALTER PROCEDURE seguridad.sp_crear_personal
    @rol_codigo           VARCHAR(30),
    @email                NVARCHAR(150),
    @password_hash        NVARCHAR(255),
    @cedula               VARCHAR(13),
    @nombres              NVARCHAR(100),
    @apellidos            NVARCHAR(100),
    @telefono             VARCHAR(15)  = NULL,
    @especialidad_id      INT          = NULL,
    @registro_profesional VARCHAR(30)  = NULL,
    @area                 NVARCHAR(80) = NULL,
    @usuario_id           INT OUTPUT,
    @personal_id          INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        IF @rol_codigo NOT IN ('MEDICO','LABORATORISTA','ADMIN')
            THROW 50003, N'Rol inválido para personal.', 1;
        IF NULLIF(LTRIM(@cedula), '') IS NULL OR NULLIF(LTRIM(@nombres), '') IS NULL OR NULLIF(LTRIM(@apellidos), '') IS NULL
            THROW 50003, N'Toda cuenta de personal requiere cédula, nombres y apellidos.', 1;
        IF EXISTS (SELECT 1 FROM seguridad.usuarios WHERE email = @email)
            THROW 50001, N'El correo electrónico ya está registrado.', 1;
        IF @rol_codigo = 'MEDICO' AND (@especialidad_id IS NULL OR @registro_profesional IS NULL)
            THROW 50003, N'El médico requiere especialidad y registro profesional.', 1;
        IF @rol_codigo = 'LABORATORISTA' AND @registro_profesional IS NULL
            THROW 50003, N'El laboratorista requiere registro profesional.', 1;
        IF @rol_codigo = 'ADMIN' AND EXISTS (SELECT 1 FROM seguridad.administradores WHERE cedula = @cedula)
            THROW 50001, N'Esta persona ya tiene una cuenta administrativa.', 1;

        BEGIN TRAN;
            INSERT INTO seguridad.usuarios (email, password_hash, email_verificado)
            VALUES (@email, @password_hash, 1);
            SET @usuario_id = SCOPE_IDENTITY();

            INSERT INTO seguridad.usuario_roles (usuario_id, rol_id)
            SELECT @usuario_id, id FROM seguridad.roles WHERE codigo = @rol_codigo;

            SET @personal_id = NULL;
            IF @rol_codigo = 'MEDICO'
            BEGIN
                INSERT INTO clinica.medicos (usuario_id, cedula, nombres, apellidos, especialidad_id, registro_profesional, telefono)
                VALUES (@usuario_id, @cedula, @nombres, @apellidos, @especialidad_id, @registro_profesional, @telefono);
                SET @personal_id = SCOPE_IDENTITY();
            END
            ELSE IF @rol_codigo = 'LABORATORISTA'
            BEGIN
                INSERT INTO clinica.laboratoristas (usuario_id, cedula, nombres, apellidos, registro_profesional, area, telefono)
                VALUES (@usuario_id, @cedula, @nombres, @apellidos, @registro_profesional, @area, @telefono);
                SET @personal_id = SCOPE_IDENTITY();
            END
            ELSE
            BEGIN
                INSERT INTO seguridad.administradores (usuario_id, cedula, nombres, apellidos, telefono)
                VALUES (@usuario_id, @cedula, @nombres, @apellidos, @telefono);
                SET @personal_id = SCOPE_IDENTITY();
            END
        COMMIT;

        SELECT @usuario_id AS usuario_id, @personal_id AS personal_id, @rol_codigo AS rol;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- 6) Vincular a una persona las cuentas de administrador que ya existen
CREATE OR ALTER PROCEDURE seguridad.sp_vincular_admin_persona
    @usuario_id INT,
    @cedula     VARCHAR(13),
    @nombres    NVARCHAR(100),
    @apellidos  NVARCHAR(100),
    @telefono   VARCHAR(15) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM seguridad.usuario_roles ur JOIN seguridad.roles r ON r.id = ur.rol_id
                   WHERE ur.usuario_id = @usuario_id AND r.codigo = 'ADMIN')
        THROW 50003, N'La cuenta no tiene el rol administrador.', 1;
    IF EXISTS (SELECT 1 FROM seguridad.administradores WHERE usuario_id = @usuario_id)
        THROW 50001, N'La cuenta ya está vinculada a una persona.', 1;
    IF EXISTS (SELECT 1 FROM seguridad.administradores WHERE cedula = @cedula)
        THROW 50001, N'Esta persona ya tiene una cuenta administrativa.', 1;
    INSERT INTO seguridad.administradores (usuario_id, cedula, nombres, apellidos, telefono)
    VALUES (@usuario_id, @cedula, @nombres, @apellidos, @telefono);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS administrador_id;
END;
GO

-- 7) Permiso de lectura para la API (los SP ya están cubiertos por EXECUTE sobre el esquema)
GRANT SELECT ON OBJECT::seguridad.vw_identidad_cuentas TO rol_api;
GO

-- 8) Despliegue desde cero: el seed (06) crea admin@bioandes.test antes de que exista la ficha de
--    administrador. Se vincula con los mismos datos del seed si la cuenta sigue sin ficha y la cédula
--    no la usa otra persona. Si ya está vinculada, no hace nada.
DECLARE @admin_seed INT = (SELECT id FROM seguridad.usuarios WHERE email = N'admin@bioandes.test');
IF @admin_seed IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM seguridad.administradores WHERE usuario_id = @admin_seed)
   AND EXISTS (SELECT 1 FROM seguridad.usuario_roles ur JOIN seguridad.roles r ON r.id = ur.rol_id
               WHERE ur.usuario_id = @admin_seed AND r.codigo = 'ADMIN')
   AND NOT EXISTS (SELECT 1 FROM seguridad.administradores WHERE cedula = '1800000001')
   AND NOT EXISTS (SELECT 1 FROM clinica.medicos       WHERE cedula = '1800000001')
   AND NOT EXISTS (SELECT 1 FROM clinica.laboratoristas WHERE cedula = '1800000001')
BEGIN
    EXEC seguridad.sp_vincular_admin_persona @usuario_id = @admin_seed, @cedula = '1800000001',
         @nombres = N'Andrea', @apellidos = N'Villacís Mora';
    PRINT 'admin@bioandes.test vinculada a su ficha de administrador.';
END;
GO

PRINT 'Script 10 completado: ficha de administrador y vínculo de cuentas por persona.';
GO