/* =====================================================================
   Script 05: Procedimientos almacenados (operaciones críticas)
   Convenciones:
   - SET XACT_ABORT ON + TRY/CATCH + transacción explícita.
   - Errores de negocio con THROW 50xxx (la API los traduce a HTTP 4xx):
       50001 email duplicado          50002 cédula duplicada       50003 rol inválido
       50004 usuario no encontrado    50010 franja sin cupo        50011 franja no disponible
       50012 cita duplicada paciente  50013 franja en el pasado    50014 paciente inválido
       50015 cita no encontrada       50016 transición de cita     50020 conflicto de concurrencia
       50021 JSON inválido            50022 examen inválido        50023 solicitud vacía
       50024 descuento inválido       50030 solicitud no pagable   50031 transición de pago
       50032 pago ya aprobado         50033 pago no encontrado     50034 método de pago inválido
       50040 solicitud no pagada      50041 detalle inválido       50042 resultado ya publicado
       50043 parámetro no pertenece   50044 resultado sin valores  50045 resultado no publicado
       50050 médico/tratamiento inválido                           50060 destino inválido
       50070..50076 catálogo de exámenes (ver sección CATÁLOGO)
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   NOTIFICACIONES (helpers internos: no abren transacción propia)
   ===================================================================== */
CREATE OR ALTER PROCEDURE notificaciones.sp_encolar_paciente
    @plantilla_codigo VARCHAR(40),
    @paciente_id      INT,
    @variables_json   NVARCHAR(MAX) = NULL,
    @entidad          VARCHAR(20)   = NULL,
    @entidad_id       INT           = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO notificaciones.notificaciones (usuario_id, email_destino, plantilla_id, variables_json, entidad, entidad_id)
    SELECT p.usuario_id, COALESCE(p.email, u.email), pl.id,
           JSON_MODIFY(COALESCE(@variables_json, N'{}'), '$.nombre', CONCAT(p.nombres, N' ', p.apellidos)),
           @entidad, @entidad_id
    FROM clinica.pacientes p
    LEFT JOIN seguridad.usuarios u ON u.id = p.usuario_id
    CROSS JOIN notificaciones.plantillas pl
    WHERE p.id = @paciente_id
      AND pl.codigo = @plantilla_codigo AND pl.activo = 1
      AND COALESCE(p.email, u.email) IS NOT NULL;
END;
GO

CREATE OR ALTER PROCEDURE notificaciones.sp_obtener_pendientes
    @lote INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tomadas TABLE (id BIGINT PRIMARY KEY);
    -- Toma un lote sin bloquear a otras instancias (READPAST) y lo marca ENVIANDO.
    ;WITH c AS (
        SELECT TOP (@lote) *
        FROM notificaciones.notificaciones WITH (ROWLOCK, UPDLOCK, READPAST)
        WHERE (estado = 'PENDIENTE' AND programada_en <= SYSUTCDATETIME())
           OR (estado = 'ENVIANDO'  AND tomada_en < DATEADD(MINUTE, -5, SYSUTCDATETIME()))
        ORDER BY id
    )
    UPDATE c SET estado = 'ENVIANDO', tomada_en = SYSUTCDATETIME()
    OUTPUT inserted.id INTO @tomadas;

    SELECT n.id, n.email_destino, pl.codigo AS plantilla, pl.asunto, pl.cuerpo_html,
           n.variables_json, n.intentos, n.entidad, n.entidad_id
    FROM notificaciones.notificaciones n
    JOIN @tomadas t ON t.id = n.id
    JOIN notificaciones.plantillas pl ON pl.id = n.plantilla_id
    ORDER BY n.id;
END;
GO

CREATE OR ALTER PROCEDURE notificaciones.sp_marcar_enviada
    @notificacion_id      BIGINT,
    @proveedor_message_id VARCHAR(150) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE notificaciones.notificaciones
    SET estado = 'ENVIADA', enviada_en = SYSUTCDATETIME(), intentos = intentos + 1,
        proveedor_message_id = @proveedor_message_id, ultimo_error = NULL
    WHERE id = @notificacion_id;
END;
GO

CREATE OR ALTER PROCEDURE notificaciones.sp_marcar_fallida
    @notificacion_id BIGINT,
    @error           NVARCHAR(1000),
    @max_intentos    TINYINT = 3
AS
BEGIN
    SET NOCOUNT ON;
    -- Reintento con backoff exponencial (2, 4, 8 ... minutos)
    UPDATE notificaciones.notificaciones
    SET intentos      = intentos + 1,
        ultimo_error  = @error,
        estado        = CASE WHEN intentos + 1 >= @max_intentos THEN 'FALLIDA' ELSE 'PENDIENTE' END,
        programada_en = DATEADD(MINUTE, POWER(2, intentos + 1), SYSUTCDATETIME())
    WHERE id = @notificacion_id;
END;
GO

/* =====================================================================
   SEGURIDAD: registro, login, tokens
   ===================================================================== */
CREATE OR ALTER PROCEDURE seguridad.sp_registrar_paciente
    @email               NVARCHAR(150),
    @password_hash       NVARCHAR(255),
    @cedula              VARCHAR(13),
    @nombres             NVARCHAR(100),
    @apellidos           NVARCHAR(100),
    @fecha_nacimiento    DATE,
    @sexo                CHAR(1),
    @telefono            VARCHAR(15)   = NULL,
    @direccion           NVARCHAR(250) = NULL,
    @tipo_sangre         VARCHAR(3)    = NULL,
    @alergias            NVARCHAR(500) = NULL,
    @contacto_emergencia NVARCHAR(150) = NULL,
    @usuario_id          INT OUTPUT,
    @paciente_id         INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        IF EXISTS (SELECT 1 FROM seguridad.usuarios WHERE email = @email)
            THROW 50001, N'El correo electrónico ya está registrado.', 1;
        IF EXISTS (SELECT 1 FROM clinica.pacientes WHERE cedula = @cedula AND usuario_id IS NOT NULL)
            THROW 50002, N'La cédula ya está asociada a una cuenta.', 1;

        BEGIN TRAN;
            INSERT INTO seguridad.usuarios (email, password_hash) VALUES (@email, @password_hash);
            SET @usuario_id = SCOPE_IDENTITY();

            INSERT INTO seguridad.usuario_roles (usuario_id, rol_id)
            SELECT @usuario_id, id FROM seguridad.roles WHERE codigo = 'PACIENTE';

            -- Si el paciente fue registrado antes en ventanilla (sin cuenta) se vincula
            SET @paciente_id = NULL;  -- el parámetro OUTPUT puede traer un valor del llamador
            SELECT @paciente_id = id FROM clinica.pacientes WITH (UPDLOCK) WHERE cedula = @cedula;
            IF @paciente_id IS NULL
            BEGIN
                INSERT INTO clinica.pacientes (usuario_id, cedula, nombres, apellidos, fecha_nacimiento, sexo,
                                               telefono, email, direccion, tipo_sangre, alergias, contacto_emergencia)
                VALUES (@usuario_id, @cedula, @nombres, @apellidos, @fecha_nacimiento, @sexo,
                        @telefono, @email, @direccion, @tipo_sangre, @alergias, @contacto_emergencia);
                SET @paciente_id = SCOPE_IDENTITY();
            END
            ELSE
                UPDATE clinica.pacientes SET usuario_id = @usuario_id, email = COALESCE(email, @email),
                       updated_at = SYSUTCDATETIME()
                WHERE id = @paciente_id;
        COMMIT;

        SELECT @usuario_id AS usuario_id, @paciente_id AS paciente_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Alta de personal (médico, laboratorista o administrador) por el administrador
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
        IF EXISTS (SELECT 1 FROM seguridad.usuarios WHERE email = @email)
            THROW 50001, N'El correo electrónico ya está registrado.', 1;
        IF @rol_codigo = 'MEDICO' AND (@especialidad_id IS NULL OR @registro_profesional IS NULL)
            THROW 50003, N'El médico requiere especialidad y registro profesional.', 1;
        IF @rol_codigo = 'LABORATORISTA' AND @registro_profesional IS NULL
            THROW 50003, N'El laboratorista requiere registro profesional.', 1;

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
        COMMIT;

        SELECT @usuario_id AS usuario_id, @personal_id AS personal_id, @rol_codigo AS rol;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE seguridad.sp_asignar_rol
    @usuario_id INT,
    @rol_codigo VARCHAR(30),
    @quitar     BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rol_id INT = (SELECT id FROM seguridad.roles WHERE codigo = @rol_codigo);
    IF @rol_id IS NULL THROW 50003, N'Rol inválido.', 1;
    IF NOT EXISTS (SELECT 1 FROM seguridad.usuarios WHERE id = @usuario_id)
        THROW 50004, N'Usuario no encontrado.', 1;

    IF @quitar = 1
        DELETE FROM seguridad.usuario_roles WHERE usuario_id = @usuario_id AND rol_id = @rol_id;
    ELSE IF NOT EXISTS (SELECT 1 FROM seguridad.usuario_roles WHERE usuario_id = @usuario_id AND rol_id = @rol_id)
        INSERT INTO seguridad.usuario_roles (usuario_id, rol_id) VALUES (@usuario_id, @rol_id);
END;
GO

-- Activar / desactivar una cuenta (al desactivar se revocan sus sesiones)
CREATE OR ALTER PROCEDURE seguridad.sp_cambiar_estado_usuario
    @usuario_id INT,
    @activo     BIT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRAN;
        UPDATE seguridad.usuarios
        SET activo = @activo, updated_at = SYSUTCDATETIME(),
            intentos_fallidos = CASE WHEN @activo = 1 THEN 0 ELSE intentos_fallidos END,
            bloqueado_hasta   = CASE WHEN @activo = 1 THEN NULL ELSE bloqueado_hasta END
        WHERE id = @usuario_id;
        IF @@ROWCOUNT = 0 THROW 50004, N'Usuario no encontrado.', 1;
        IF @activo = 0
            UPDATE seguridad.refresh_tokens SET revocado = 1, revocado_en = SYSUTCDATETIME()
            WHERE usuario_id = @usuario_id AND revocado = 0;
    COMMIT;
    SELECT @usuario_id AS usuario_id, @activo AS activo;
END;
GO

-- Datos necesarios para autenticar y emitir el JWT (la API verifica el hash)
CREATE OR ALTER PROCEDURE seguridad.sp_obtener_usuario_login
    @email NVARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.id AS usuario_id, u.email, u.password_hash, u.activo, u.bloqueado_hasta,
           vr.roles, vr.paciente_id, vr.medico_id, vr.laboratorista_id, vr.nombre_completo,
           (SELECT STRING_AGG(pm.codigo, ',')
              FROM (SELECT DISTINCT pe.codigo
                      FROM seguridad.usuario_roles ur
                      JOIN seguridad.rol_permisos rp ON rp.rol_id = ur.rol_id
                      JOIN seguridad.permisos pe     ON pe.id = rp.permiso_id
                     WHERE ur.usuario_id = u.id) pm) AS permisos
    FROM seguridad.usuarios u
    JOIN seguridad.vw_usuarios_roles vr ON vr.usuario_id = u.id
    WHERE u.email = @email;
END;
GO

-- Registra intento de login; bloquea la cuenta tras N fallos consecutivos
CREATE OR ALTER PROCEDURE seguridad.sp_registrar_acceso
    @email           NVARCHAR(150),
    @exito           BIT,
    @ip              VARCHAR(45)   = NULL,
    @user_agent      NVARCHAR(300) = NULL,
    @motivo          NVARCHAR(200) = NULL,
    @max_intentos    TINYINT = 5,
    @minutos_bloqueo INT     = 15
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @usuario_id INT = (SELECT id FROM seguridad.usuarios WHERE email = @email);

    BEGIN TRAN;
        INSERT INTO auditoria.accesos (usuario_id, email, exito, motivo, ip, user_agent)
        VALUES (@usuario_id, @email, @exito, @motivo, @ip, @user_agent);

        IF @usuario_id IS NOT NULL
        BEGIN
            IF @exito = 1
                UPDATE seguridad.usuarios
                SET intentos_fallidos = 0, bloqueado_hasta = NULL, ultimo_acceso = SYSUTCDATETIME()
                WHERE id = @usuario_id;
            ELSE
                UPDATE seguridad.usuarios
                SET intentos_fallidos = CASE WHEN intentos_fallidos < 255 THEN intentos_fallidos + 1 ELSE 255 END,
                    bloqueado_hasta   = CASE WHEN intentos_fallidos + 1 >= @max_intentos
                                             THEN DATEADD(MINUTE, @minutos_bloqueo, SYSUTCDATETIME())
                                             ELSE bloqueado_hasta END
                WHERE id = @usuario_id;
        END
    COMMIT;

    SELECT u.id AS usuario_id, u.intentos_fallidos, u.bloqueado_hasta
    FROM seguridad.usuarios u WHERE u.id = @usuario_id;
END;
GO

CREATE OR ALTER PROCEDURE seguridad.sp_cambiar_password
    @usuario_id    INT,
    @nuevo_hash    NVARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRAN;
        UPDATE seguridad.usuarios SET password_hash = @nuevo_hash, updated_at = SYSUTCDATETIME()
        WHERE id = @usuario_id;
        IF @@ROWCOUNT = 0 THROW 50004, N'Usuario no encontrado.', 1;
        -- Al cambiar la contraseña se invalidan todas las sesiones activas
        UPDATE seguridad.refresh_tokens SET revocado = 1, revocado_en = SYSUTCDATETIME()
        WHERE usuario_id = @usuario_id AND revocado = 0;
    COMMIT;
END;
GO

CREATE OR ALTER PROCEDURE seguridad.sp_guardar_refresh_token
    @usuario_id INT,
    @jti        VARCHAR(64),
    @expira_en  DATETIME2(0),
    @ip         VARCHAR(45)   = NULL,
    @user_agent NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO seguridad.refresh_tokens (usuario_id, jti, expira_en, ip, user_agent)
    VALUES (@usuario_id, @jti, @expira_en, @ip, @user_agent);
END;
GO

CREATE OR ALTER PROCEDURE seguridad.sp_validar_refresh_token
    @jti VARCHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT rt.usuario_id, rt.expira_en,
           CAST(CASE WHEN rt.revocado = 0 AND rt.expira_en > SYSUTCDATETIME() AND u.activo = 1 THEN 1 ELSE 0 END AS BIT) AS valido
    FROM seguridad.refresh_tokens rt
    JOIN seguridad.usuarios u ON u.id = rt.usuario_id
    WHERE rt.jti = @jti;
END;
GO

CREATE OR ALTER PROCEDURE seguridad.sp_revocar_refresh_token
    @jti VARCHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE seguridad.refresh_tokens SET revocado = 1, revocado_en = SYSUTCDATETIME()
    WHERE jti = @jti AND revocado = 0;
END;
GO

/* =====================================================================
   AGENDA: franjas y citas (escenario crítico de concurrencia)
   ===================================================================== */
CREATE OR ALTER PROCEDURE agenda.sp_generar_franjas
    @desde DATE,
    @hasta DATE
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @hasta < @desde OR DATEDIFF(DAY, @desde, @hasta) > 366
        THROW 50011, N'Rango de fechas inválido (máximo 366 días).', 1;

    ;WITH nums AS (
        SELECT TOP (2000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS k
        FROM sys.all_columns
    ),
    dias AS (
        SELECT DATEADD(DAY, n.k, @desde) AS fecha
        FROM nums n
        WHERE n.k <= DATEDIFF(DAY, @desde, @hasta)
    )
    INSERT INTO agenda.franjas_horarias (fecha, hora_inicio, hora_fin, capacidad)
    SELECT d.fecha,
           DATEADD(MINUTE, s.k * h.duracion_slot_min, h.hora_inicio),
           DATEADD(MINUTE, (s.k + 1) * h.duracion_slot_min, h.hora_inicio),
           h.capacidad_por_slot
    FROM dias d
    JOIN agenda.horarios_atencion h
         ON h.activo = 1
        AND h.dia_semana = (DATEDIFF(DAY, '19000101', d.fecha) % 7) + 1   -- 1900-01-01 fue lunes
    JOIN nums s
         ON s.k < DATEDIFF(MINUTE, h.hora_inicio, h.hora_fin) / h.duracion_slot_min
    WHERE NOT EXISTS (SELECT 1 FROM agenda.franjas_horarias f
                      WHERE f.fecha = d.fecha
                        AND f.hora_inicio = DATEADD(MINUTE, s.k * h.duracion_slot_min, h.hora_inicio));

    SELECT @@ROWCOUNT AS franjas_creadas;
END;
GO

/* ---------------------------------------------------------------------
   RESERVA CON CONTROL DE CONCURRENCIA (versión de producción)
   - UPDLOCK + HOLDLOCK sobre la fila de la franja: dos reservas simultáneas
     del mismo horario se serializan; la segunda lee el cupo ya actualizado.
     (Funciona también con READ_COMMITTED_SNAPSHOT, activo por defecto en Azure SQL).
   - CHECK (ocupados <= capacidad) e índice único filtrado como última barrera.
   --------------------------------------------------------------------- */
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
    DECLARE @capacidad SMALLINT, @ocupados SMALLINT, @estado VARCHAR(12), @fecha DATE, @hora TIME(0), @n BIGINT;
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
            IF EXISTS (SELECT 1 FROM agenda.citas
                       WHERE paciente_id = @paciente_id AND franja_id = @franja_id AND estado <> 'CANCELADA')
                THROW 50012, N'El paciente ya tiene una cita en esta franja.', 1;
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

/* ---------------------------------------------------------------------
   RESERVA SIN CONTROL DE CONCURRENCIA (solo para la prueba comparativa
   de la Fase VI). Lee el cupo sin bloqueo, espera @espera (ventana de
   carrera) y escribe un valor calculado en memoria -> "lost update":
   dos pacientes obtienen la misma franja de capacidad 1.
   NO usar en producción.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE agenda.sp_reservar_cita_sin_control
    @paciente_id INT,
    @franja_id   INT,
    @espera      CHAR(8) = '00:00:03',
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
    INSERT INTO agenda.citas (codigo, paciente_id, franja_id, estado, motivo, canal)
    VALUES (@codigo, @paciente_id, @franja_id, 'RESERVADA', N'Prueba sin control de concurrencia', 'ANGULAR');
    SET @cita_id = SCOPE_IDENTITY();

    SELECT @cita_id AS cita_id, @codigo AS codigo;
END;
GO

-- Cancelación con control optimista (row_ver) y liberación del cupo
CREATE OR ALTER PROCEDURE agenda.sp_cancelar_cita
    @cita_id  INT,
    @motivo   NVARCHAR(300) = NULL,
    @row_ver  BINARY(8)     = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @franja_id INT, @rv BINARY(8), @paciente_id INT, @codigo VARCHAR(20);
    BEGIN TRY
        BEGIN TRAN;
            SELECT @estado = estado, @franja_id = franja_id, @rv = row_ver, @paciente_id = paciente_id, @codigo = codigo
            FROM agenda.citas WITH (UPDLOCK, ROWLOCK)
            WHERE id = @cita_id;

            IF @estado IS NULL THROW 50015, N'Cita no encontrada.', 1;
            IF @row_ver IS NOT NULL AND @row_ver <> @rv
                THROW 50020, N'La cita fue modificada por otro usuario. Recargue e intente nuevamente.', 1;
            IF @estado NOT IN ('RESERVADA','CONFIRMADA')
                THROW 50016, N'Solo se pueden cancelar citas reservadas o confirmadas.', 1;

            -- Bloqueo de la franja en el mismo orden que la reserva (evita interbloqueos)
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

CREATE OR ALTER PROCEDURE agenda.sp_actualizar_estado_cita
    @cita_id      INT,
    @estado_nuevo VARCHAR(12),
    @row_ver      BINARY(8) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @rv BINARY(8);
    BEGIN TRY
        BEGIN TRAN;
            SELECT @estado = estado, @rv = row_ver FROM agenda.citas WITH (UPDLOCK, ROWLOCK) WHERE id = @cita_id;
            IF @estado IS NULL THROW 50015, N'Cita no encontrada.', 1;
            IF @row_ver IS NOT NULL AND @row_ver <> @rv
                THROW 50020, N'La cita fue modificada por otro usuario.', 1;
            IF NOT ((@estado = 'RESERVADA'  AND @estado_nuevo IN ('CONFIRMADA','ATENDIDA','NO_ASISTIO'))
                 OR (@estado = 'CONFIRMADA' AND @estado_nuevo IN ('ATENDIDA','NO_ASISTIO')))
                THROW 50016, N'Transición de estado de cita no permitida.', 1;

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

/* =====================================================================
   LABORATORIO: solicitudes, muestras y resultados
   ===================================================================== */
-- @examenes_json: '[{"tipo_examen_id":1},{"tipo_examen_id":5}]'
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
           AND NOT EXISTS (SELECT 1 FROM agenda.citas WHERE id = @cita_id AND paciente_id = @paciente_id AND estado <> 'CANCELADA')
            THROW 50015, N'La cita no existe o no pertenece al paciente.', 1;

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

CREATE OR ALTER PROCEDURE laboratorio.sp_actualizar_solicitud
    @solicitud_id   INT,
    @examenes_json  NVARCHAR(MAX),
    @observaciones  NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(15), @subtotal DECIMAL(10,2), @descuento DECIMAL(10,2);
    DECLARE @ex TABLE (tipo_examen_id INT PRIMARY KEY);
    BEGIN TRY
        IF ISJSON(@examenes_json) <> 1
            THROW 50021, N'Formato JSON de exámenes inválido.', 1;

        INSERT INTO @ex (tipo_examen_id)
        SELECT j.tipo_examen_id
        FROM OPENJSON(@examenes_json) WITH (tipo_examen_id INT '$.tipo_examen_id') j
        WHERE j.tipo_examen_id IS NOT NULL;

        IF NOT EXISTS (SELECT 1 FROM @ex)
            THROW 50023, N'La solicitud debe incluir al menos un examen.', 1;
        IF (SELECT COUNT(*) FROM @ex) > 20
            THROW 50024, N'Puede seleccionar hasta 20 exámenes.', 1;
        IF EXISTS (
            SELECT 1 FROM @ex e
            WHERE NOT EXISTS (
                SELECT 1 FROM laboratorio.tipos_examen t
                WHERE t.id = e.tipo_examen_id AND t.activo = 1
            )
        )
            THROW 50022, N'Uno o más exámenes no existen o están inactivos.', 1;

        BEGIN TRAN;
            SELECT @estado = estado, @descuento = descuento
            FROM laboratorio.solicitudes_examen WITH (UPDLOCK, ROWLOCK)
            WHERE id = @solicitud_id;

            IF @estado IS NULL
                THROW 50030, N'Solicitud no encontrada.', 1;
            IF @estado <> 'PENDIENTE_PAGO'
                THROW 50030, N'Solo se pueden modificar solicitudes pendientes de pago.', 1;
            IF EXISTS (
                SELECT 1 FROM pagos.pagos
                WHERE solicitud_id = @solicitud_id AND estado IN ('PENDIENTE', 'PROCESANDO')
            )
                THROW 50030, N'Finalice o espere a que expire el pago iniciado antes de modificar la solicitud.', 1;
            IF EXISTS (
                SELECT 1
                FROM laboratorio.solicitud_detalle d
                LEFT JOIN laboratorio.resultados r ON r.detalle_id = d.id
                WHERE d.solicitud_id = @solicitud_id
                  AND (d.estado <> 'PENDIENTE' OR d.codigo_muestra IS NOT NULL OR r.id IS NOT NULL)
            )
                THROW 50030, N'La solicitud ya tiene exámenes en proceso y no se puede modificar.', 1;

            SELECT @subtotal = SUM(t.precio)
            FROM @ex e
            JOIN laboratorio.tipos_examen t ON t.id = e.tipo_examen_id;

            IF @subtotal < @descuento
                THROW 50024, N'El nuevo subtotal no puede ser menor al descuento aplicado.', 1;

            DELETE FROM laboratorio.solicitud_detalle
            WHERE solicitud_id = @solicitud_id;

            INSERT INTO laboratorio.solicitud_detalle (solicitud_id, tipo_examen_id, precio_unitario)
            SELECT @solicitud_id, t.id, t.precio
            FROM @ex e
            JOIN laboratorio.tipos_examen t ON t.id = e.tipo_examen_id;

            UPDATE laboratorio.solicitudes_examen
            SET observaciones = @observaciones,
                subtotal = @subtotal,
                total = @subtotal - @descuento,
                updated_at = SYSUTCDATETIME()
            WHERE id = @solicitud_id;
        COMMIT;

        SELECT @solicitud_id AS solicitud_id, @subtotal - @descuento AS total, 'PENDIENTE_PAGO' AS estado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE laboratorio.sp_anular_solicitud
    @solicitud_id INT,
    @motivo       NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
            DECLARE @estado VARCHAR(15) = (SELECT estado FROM laboratorio.solicitudes_examen WITH (UPDLOCK) WHERE id = @solicitud_id);
            IF @estado IS NULL THROW 50030, N'Solicitud no encontrada.', 1;
            IF @estado <> 'PENDIENTE_PAGO'
                THROW 50030, N'Solo se pueden anular solicitudes pendientes de pago.', 1;

            UPDATE laboratorio.solicitud_detalle SET estado = 'ANULADO', updated_at = SYSUTCDATETIME() WHERE solicitud_id = @solicitud_id;
            UPDATE laboratorio.solicitudes_examen
            SET estado = 'ANULADA', observaciones = CONCAT(observaciones, N' | Anulada: ', @motivo), updated_at = SYSUTCDATETIME()
            WHERE id = @solicitud_id;
            UPDATE pagos.pagos SET estado = 'EXPIRADO', motivo_rechazo = N'Solicitud anulada', updated_at = SYSUTCDATETIME()
            WHERE solicitud_id = @solicitud_id AND estado IN ('PENDIENTE','PROCESANDO');
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE laboratorio.sp_registrar_muestra
    @detalle_id       INT,
    @laboratorista_id INT,
    @codigo_muestra   VARCHAR(20) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado_det VARCHAR(15), @estado_sol VARCHAR(15), @solicitud_id INT, @n BIGINT;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.laboratoristas WHERE id = @laboratorista_id AND activo = 1)
            THROW 50041, N'Laboratorista inválido.', 1;

        BEGIN TRAN;
            SELECT @estado_det = d.estado, @solicitud_id = d.solicitud_id, @estado_sol = s.estado
            FROM laboratorio.solicitud_detalle d WITH (UPDLOCK, ROWLOCK)
            JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id
            WHERE d.id = @detalle_id;

            IF @estado_det IS NULL THROW 50041, N'Detalle de solicitud no encontrado.', 1;
            IF @estado_sol NOT IN ('PAGADA','EN_PROCESO')
                THROW 50040, N'La solicitud no ha sido pagada.', 1;
            IF @estado_det <> 'PENDIENTE'
                THROW 50041, N'La muestra de este examen ya fue registrada.', 1;

            IF @codigo_muestra IS NULL
            BEGIN
                SET @n = NEXT VALUE FOR laboratorio.seq_muestra;
                SET @codigo_muestra = CONCAT('MUE-', RIGHT(CONCAT('0000000', @n), 7));
            END

            UPDATE laboratorio.solicitud_detalle
            SET estado = 'MUESTRA_TOMADA', codigo_muestra = @codigo_muestra, fecha_toma_muestra = SYSUTCDATETIME(),
                laboratorista_id = @laboratorista_id, updated_at = SYSUTCDATETIME()
            WHERE id = @detalle_id;

            UPDATE laboratorio.solicitudes_examen
            SET estado = 'EN_PROCESO', updated_at = SYSUTCDATETIME()
            WHERE id = @solicitud_id AND estado = 'PAGADA';
        COMMIT;

        SELECT @detalle_id AS detalle_id, @codigo_muestra AS codigo_muestra;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- @valores_json: '[{"parametro_id":1,"valor_numerico":13.5},{"parametro_id":2,"valor_texto":"Negativo"}]'
CREATE OR ALTER PROCEDURE laboratorio.sp_registrar_resultado
    @detalle_id       INT,
    @laboratorista_id INT,
    @valores_json     NVARCHAR(MAX),
    @conclusion       NVARCHAR(1000) = NULL,
    @es_correccion    BIT            = 0,
    @resultado_id     INT            = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @v TABLE (parametro_id INT PRIMARY KEY, valor_numerico DECIMAL(12,4) NULL, valor_texto NVARCHAR(200) NULL);
    DECLARE @tipo_examen_id INT, @estado_det VARCHAR(15), @solicitud_id INT, @estado_res VARCHAR(12);
    BEGIN TRY
        IF ISJSON(@valores_json) <> 1 THROW 50021, N'Formato JSON de valores inválido.', 1;
        IF NOT EXISTS (SELECT 1 FROM clinica.laboratoristas WHERE id = @laboratorista_id AND activo = 1)
            THROW 50041, N'Laboratorista inválido.', 1;

        INSERT INTO @v (parametro_id, valor_numerico, valor_texto)
        SELECT j.parametro_id, j.valor_numerico, j.valor_texto
        FROM OPENJSON(@valores_json)
             WITH (parametro_id INT '$.parametro_id', valor_numerico DECIMAL(12,4) '$.valor_numerico',
                   valor_texto NVARCHAR(200) '$.valor_texto') j
        WHERE j.parametro_id IS NOT NULL AND (j.valor_numerico IS NOT NULL OR j.valor_texto IS NOT NULL);

        IF NOT EXISTS (SELECT 1 FROM @v) THROW 50044, N'Debe registrar al menos un valor.', 1;

        BEGIN TRAN;
            SELECT @tipo_examen_id = tipo_examen_id, @estado_det = estado, @solicitud_id = solicitud_id
            FROM laboratorio.solicitud_detalle WITH (UPDLOCK, ROWLOCK)
            WHERE id = @detalle_id;

            IF @tipo_examen_id IS NULL THROW 50041, N'Detalle de solicitud no encontrado.', 1;
            IF EXISTS (SELECT 1 FROM @v v WHERE NOT EXISTS (
                           SELECT 1 FROM laboratorio.parametros_examen p
                           WHERE p.id = v.parametro_id AND p.tipo_examen_id = @tipo_examen_id))
                THROW 50043, N'Uno o más parámetros no pertenecen al tipo de examen.', 1;

            SET @resultado_id = NULL;
            SELECT @resultado_id = id, @estado_res = estado
            FROM laboratorio.resultados WITH (UPDLOCK, ROWLOCK)
            WHERE detalle_id = @detalle_id;

            IF @resultado_id IS NULL
            BEGIN
                IF @estado_det NOT IN ('MUESTRA_TOMADA','EN_ANALISIS')
                    THROW 50041, N'Debe registrarse la muestra antes del resultado.', 1;
                INSERT INTO laboratorio.resultados (detalle_id, laboratorista_id, estado, conclusion)
                VALUES (@detalle_id, @laboratorista_id, 'BORRADOR', @conclusion);
                SET @resultado_id = SCOPE_IDENTITY();
            END
            ELSE IF @estado_res IN ('VALIDADO','PUBLICADO','CORREGIDO')
            BEGIN
                IF @es_correccion = 0
                    THROW 50042, N'El resultado ya fue publicado; use el modo corrección.', 1;
                UPDATE laboratorio.resultados
                SET estado = 'BORRADOR', version = version + 1, conclusion = COALESCE(@conclusion, conclusion),
                    laboratorista_id = @laboratorista_id, validado_por = NULL, fecha_validacion = NULL,
                    fecha_resultado = SYSUTCDATETIME(), updated_at = SYSUTCDATETIME()
                WHERE id = @resultado_id;
                UPDATE laboratorio.solicitudes_examen SET estado = 'EN_PROCESO', updated_at = SYSUTCDATETIME()
                WHERE id = @solicitud_id AND estado = 'COMPLETADA';
            END
            ELSE
                UPDATE laboratorio.resultados
                SET conclusion = COALESCE(@conclusion, conclusion), laboratorista_id = @laboratorista_id,
                    fecha_resultado = SYSUTCDATETIME(), updated_at = SYSUTCDATETIME()
                WHERE id = @resultado_id;

            DELETE FROM laboratorio.resultado_valores WHERE resultado_id = @resultado_id;

            INSERT INTO laboratorio.resultado_valores (resultado_id, parametro_id, valor_numerico, valor_texto, fuera_rango)
            SELECT @resultado_id, v.parametro_id, v.valor_numerico, v.valor_texto,
                   CASE WHEN v.valor_numerico IS NOT NULL
                             AND ((p.valor_min IS NOT NULL AND v.valor_numerico < p.valor_min)
                               OR (p.valor_max IS NOT NULL AND v.valor_numerico > p.valor_max)) THEN 1
                        WHEN v.valor_numerico IS NULL AND p.referencia_texto IS NOT NULL
                             AND p.referencia_texto <> N'Informativo'
                             AND v.valor_texto <> p.referencia_texto THEN 1
                        ELSE 0 END
            FROM @v v
            JOIN laboratorio.parametros_examen p ON p.id = v.parametro_id;

            UPDATE laboratorio.solicitud_detalle SET estado = 'EN_ANALISIS', updated_at = SYSUTCDATETIME()
            WHERE id = @detalle_id;
        COMMIT;

        SELECT @resultado_id AS resultado_id, 'BORRADOR' AS estado,
               (SELECT COUNT(*) FROM laboratorio.resultado_valores WHERE resultado_id = @resultado_id AND fuera_rango = 1) AS valores_fuera_rango;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Validación y publicación (control optimista con row_ver). Dispara replicación y notificación.
CREATE OR ALTER PROCEDURE laboratorio.sp_validar_publicar_resultado
    @resultado_id INT,
    @validado_por INT,
    @row_ver      BINARY(8) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12), @rv BINARY(8), @detalle_id INT, @solicitud_id INT, @paciente_id INT,
            @version INT, @examen NVARCHAR(150), @sol_codigo VARCHAR(20), @nuevo_estado VARCHAR(12);
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.laboratoristas WHERE id = @validado_por AND activo = 1)
            THROW 50041, N'Validador inválido.', 1;

        BEGIN TRAN;
            SELECT @estado = r.estado, @rv = r.row_ver, @detalle_id = r.detalle_id, @version = r.version,
                   @solicitud_id = d.solicitud_id, @paciente_id = s.paciente_id, @examen = t.nombre, @sol_codigo = s.codigo
            FROM laboratorio.resultados r WITH (UPDLOCK, ROWLOCK)
            JOIN laboratorio.solicitud_detalle d  ON d.id = r.detalle_id
            JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id
            JOIN laboratorio.tipos_examen t       ON t.id = d.tipo_examen_id
            WHERE r.id = @resultado_id;

            IF @estado IS NULL THROW 50045, N'Resultado no encontrado.', 1;
            IF @row_ver IS NOT NULL AND @row_ver <> @rv
                THROW 50020, N'El resultado fue modificado por otro usuario. Recargue e intente nuevamente.', 1;
            IF @estado NOT IN ('BORRADOR','VALIDADO')
                THROW 50042, N'El resultado ya se encuentra publicado.', 1;
            IF NOT EXISTS (SELECT 1 FROM laboratorio.resultado_valores WHERE resultado_id = @resultado_id)
                THROW 50044, N'El resultado no tiene valores registrados.', 1;

            SET @nuevo_estado = CASE WHEN @version > 1 THEN 'CORREGIDO' ELSE 'PUBLICADO' END;

            UPDATE laboratorio.resultados
            SET estado = @nuevo_estado, validado_por = @validado_por, fecha_validacion = SYSUTCDATETIME(),
                updated_at = SYSUTCDATETIME()
            WHERE id = @resultado_id;

            UPDATE laboratorio.solicitud_detalle SET estado = 'COMPLETADO', updated_at = SYSUTCDATETIME()
            WHERE id = @detalle_id;

            IF NOT EXISTS (SELECT 1 FROM laboratorio.solicitud_detalle
                           WHERE solicitud_id = @solicitud_id AND estado NOT IN ('COMPLETADO','ANULADO'))
                UPDATE laboratorio.solicitudes_examen SET estado = 'COMPLETADA', updated_at = SYSUTCDATETIME()
                WHERE id = @solicitud_id;

            DECLARE @vars NVARCHAR(MAX) =
                (SELECT @sol_codigo AS solicitud, @examen AS examen, @version AS version FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            EXEC notificaciones.sp_encolar_paciente 'RESULTADO_DISPONIBLE', @paciente_id, @vars, 'RESULTADO', @resultado_id;
        COMMIT;

        SELECT @resultado_id AS resultado_id, @nuevo_estado AS estado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE laboratorio.sp_registrar_reporte_pdf
    @tipo          VARCHAR(20),
    @generado_por  INT,
    @solicitud_id  INT           = NULL,
    @resultado_id  INT           = NULL,
    @accion        VARCHAR(10)   = 'GENERADO',
    @ruta_archivo  NVARCHAR(400) = NULL,
    @hash_sha256   CHAR(64)      = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO laboratorio.reportes_pdf (tipo, solicitud_id, resultado_id, generado_por, accion, ruta_archivo, hash_sha256)
    VALUES (@tipo, @solicitud_id, @resultado_id, @generado_por, @accion, @ruta_archivo, @hash_sha256);
    SELECT SCOPE_IDENTITY() AS reporte_id;
END;
GO

/* =====================================================================
   PAGOS (pasarela sandbox / simulación) – idempotentes
   ===================================================================== */
CREATE OR ALTER PROCEDURE pagos.sp_iniciar_pago
    @solicitud_id       INT,
    @metodo_codigo      VARCHAR(20),
    @idempotency_key    VARCHAR(64),
    @minutos_expiracion INT = 30,
    @pago_id            INT         = NULL OUTPUT,
    @codigo             VARCHAR(20) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @metodo_id INT, @estado_sol VARCHAR(15), @total DECIMAL(10,2), @paciente_id INT, @n BIGINT;
    BEGIN TRY
        -- Idempotencia: el mismo request repetido devuelve el mismo pago
        SELECT @pago_id = NULL, @codigo = NULL;   -- los parámetros OUTPUT pueden traer valores del llamador
        SELECT @pago_id = id, @codigo = codigo FROM pagos.pagos WHERE idempotency_key = @idempotency_key;
        IF @pago_id IS NOT NULL
        BEGIN
            SELECT id AS pago_id, codigo, estado, monto, moneda, fecha_expiracion, url_checkout, CAST(1 AS BIT) AS reutilizado
            FROM pagos.pagos WHERE id = @pago_id;
            RETURN;
        END

        SELECT @metodo_id = id FROM pagos.metodos_pago WHERE codigo = @metodo_codigo AND activo = 1;
        IF @metodo_id IS NULL THROW 50034, N'Método de pago inválido.', 1;

        BEGIN TRAN;
            SELECT @estado_sol = estado, @total = total, @paciente_id = paciente_id
            FROM laboratorio.solicitudes_examen WITH (UPDLOCK, ROWLOCK)
            WHERE id = @solicitud_id;

            IF @estado_sol IS NULL THROW 50030, N'Solicitud no encontrada.', 1;
            IF @estado_sol <> 'PENDIENTE_PAGO' THROW 50030, N'La solicitud no está pendiente de pago.', 1;
            IF @total <= 0 THROW 50030, N'La solicitud no tiene valor a pagar.', 1;

            -- Expira intentos abiertos vencidos del mismo método
            UPDATE pagos.pagos
            SET estado = 'EXPIRADO', motivo_rechazo = N'Pago no confirmado dentro del tiempo límite', updated_at = SYSUTCDATETIME()
            WHERE solicitud_id = @solicitud_id AND metodo_id = @metodo_id
              AND estado IN ('PENDIENTE','PROCESANDO') AND fecha_expiracion <= SYSUTCDATETIME();

            -- Si hay un intento abierto vigente del mismo método se reutiliza
            SELECT @pago_id = id, @codigo = codigo FROM pagos.pagos
            WHERE solicitud_id = @solicitud_id AND metodo_id = @metodo_id AND estado IN ('PENDIENTE','PROCESANDO');

            IF @pago_id IS NULL
            BEGIN
                SET @n = NEXT VALUE FOR pagos.seq_pago;
                SET @codigo = CONCAT('PAG-', RIGHT(CONCAT('000000', @n), 6));
                INSERT INTO pagos.pagos (codigo, solicitud_id, paciente_id, metodo_id, monto, idempotency_key, fecha_expiracion)
                VALUES (@codigo, @solicitud_id, @paciente_id, @metodo_id, @total, @idempotency_key,
                        DATEADD(MINUTE, @minutos_expiracion, SYSUTCDATETIME()));
                SET @pago_id = SCOPE_IDENTITY();

                INSERT INTO pagos.pago_eventos (pago_id, estado_anterior, estado_nuevo, origen, payload_json)
                VALUES (@pago_id, NULL, 'PENDIENTE', 'API',
                        (SELECT @metodo_codigo AS metodo, @total AS monto FOR JSON PATH, WITHOUT_ARRAY_WRAPPER));
            END
        COMMIT;

        SELECT id AS pago_id, codigo, estado, monto, moneda, fecha_expiracion, url_checkout, CAST(0 AS BIT) AS reutilizado
        FROM pagos.pagos WHERE id = @pago_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Guarda la referencia externa y pasa el pago a PROCESANDO:
--   PayPal: id de la orden creada (y URL de aprobación); transferencia/QR: n.º de comprobante reportado por el paciente
CREATE OR ALTER PROCEDURE pagos.sp_asignar_referencia_pago
    @pago_id            INT,
    @referencia_externa VARCHAR(120),
    @url_checkout       NVARCHAR(500) = NULL,
    @payload_json       NVARCHAR(MAX) = NULL     -- datos adicionales para la trazabilidad (p. ej. banco y fecha)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12);
    BEGIN TRY
        BEGIN TRAN;
            SELECT @estado = estado FROM pagos.pagos WITH (UPDLOCK, ROWLOCK) WHERE id = @pago_id;
            IF @estado IS NULL THROW 50033, N'Pago no encontrado.', 1;
            IF @estado NOT IN ('PENDIENTE','PROCESANDO') THROW 50031, N'El pago ya no admite cambios.', 1;
            IF @payload_json IS NOT NULL AND ISJSON(@payload_json) <> 1 THROW 50021, N'Payload JSON inválido.', 1;

            INSERT INTO pagos.pago_eventos (pago_id, estado_anterior, estado_nuevo, origen, payload_json)
            VALUES (@pago_id, @estado, 'PROCESANDO', 'API',
                    COALESCE(@payload_json,
                             (SELECT @referencia_externa AS referencia_externa FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)));

            UPDATE pagos.pagos
            SET estado = 'PROCESANDO', referencia_externa = @referencia_externa,
                url_checkout = COALESCE(@url_checkout, url_checkout), updated_at = SYSUTCDATETIME()
            WHERE id = @pago_id;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   Confirmación de pago (webhook, polling o simulación manual)
   - Idempotente por evento_externo_id (webhooks repetidos no duplican efectos).
   - Valida la máquina de estados del pago.
   - APROBADO: solicitud -> PAGADA, cita -> CONFIRMADA, notifica.
   - RECHAZADO/EXPIRADO: registra motivo y notifica; la solicitud sigue pagable.
   --------------------------------------------------------------------- */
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

                UPDATE c SET estado = 'CONFIRMADA', updated_at = SYSUTCDATETIME()
                FROM agenda.citas c
                JOIN laboratorio.solicitudes_examen s ON s.cita_id = c.id
                WHERE s.id = @solicitud_id AND c.estado = 'RESERVADA';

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

-- Job periódico: pagos no confirmados dentro del plazo -> EXPIRADO
CREATE OR ALTER PROCEDURE pagos.sp_expirar_pagos_pendientes
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @exp TABLE (pago_id INT, paciente_id INT, estado_anterior VARCHAR(12), codigo VARCHAR(20), monto DECIMAL(10,2));
    BEGIN TRY
        BEGIN TRAN;
            UPDATE pagos.pagos
            SET estado = 'EXPIRADO', motivo_rechazo = N'Pago no confirmado dentro del tiempo límite', updated_at = SYSUTCDATETIME()
            OUTPUT inserted.id, inserted.paciente_id, deleted.estado, inserted.codigo, inserted.monto INTO @exp
            WHERE estado IN ('PENDIENTE','PROCESANDO') AND fecha_expiracion < SYSUTCDATETIME();

            INSERT INTO pagos.pago_eventos (pago_id, estado_anterior, estado_nuevo, origen)
            SELECT pago_id, estado_anterior, 'EXPIRADO', 'JOB' FROM @exp;

            INSERT INTO notificaciones.notificaciones (usuario_id, email_destino, plantilla_id, variables_json, entidad, entidad_id)
            SELECT p.usuario_id, COALESCE(p.email, u.email), pl.id,
                   (SELECT e.codigo AS pago, e.monto, 'EXPIRADO' AS estado, CONCAT(p.nombres, N' ', p.apellidos) AS nombre,
                           N'Pago no confirmado dentro del tiempo límite' AS motivo
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
                   'PAGO', e.pago_id
            FROM @exp e
            JOIN clinica.pacientes p ON p.id = e.paciente_id
            LEFT JOIN seguridad.usuarios u ON u.id = p.usuario_id
            CROSS JOIN notificaciones.plantillas pl
            WHERE pl.codigo = 'PAGO_RECHAZADO' AND COALESCE(p.email, u.email) IS NOT NULL;
        COMMIT;

        SELECT COUNT(*) AS pagos_expirados FROM @exp;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

/* =====================================================================
   CLÍNICA: observaciones, tratamientos y seguimiento del médico tratante
   ===================================================================== */
CREATE OR ALTER PROCEDURE clinica.sp_registrar_observacion
    @resultado_id   INT,
    @medico_id      INT,
    @observacion    NVARCHAR(2000),
    @observacion_id INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.medicos WHERE id = @medico_id AND activo = 1)
            THROW 50050, N'Médico inválido.', 1;
        IF NOT EXISTS (SELECT 1 FROM laboratorio.resultados WHERE id = @resultado_id AND estado IN ('PUBLICADO','CORREGIDO'))
            THROW 50045, N'Solo se pueden observar resultados publicados.', 1;

        BEGIN TRAN;
            INSERT INTO clinica.observaciones_medicas (resultado_id, medico_id, observacion)
            VALUES (@resultado_id, @medico_id, @observacion);
            SET @observacion_id = SCOPE_IDENTITY();
        COMMIT;
        SELECT @observacion_id AS observacion_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- @indicaciones_json: '[{"medicamento":"Metformina","dosis":"850 mg","frecuencia":"Cada 12 h","duracion_dias":30,"via":"ORAL","indicaciones":"Con alimentos"}]'
CREATE OR ALTER PROCEDURE clinica.sp_registrar_tratamiento
    @paciente_id       INT,
    @medico_id         INT,
    @diagnostico       NVARCHAR(300),
    @solicitud_id      INT            = NULL,
    @cie10             VARCHAR(10)    = NULL,
    @descripcion       NVARCHAR(2000) = NULL,
    @fecha_inicio      DATE           = NULL,
    @fecha_fin         DATE           = NULL,
    @indicaciones_json NVARCHAR(MAX)  = NULL,
    @tratamiento_id    INT            = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.medicos WHERE id = @medico_id AND activo = 1)
            THROW 50050, N'Médico inválido.', 1;
        IF NOT EXISTS (SELECT 1 FROM clinica.pacientes WHERE id = @paciente_id AND activo = 1)
            THROW 50014, N'El paciente no existe o está inactivo.', 1;
        IF @solicitud_id IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM laboratorio.solicitudes_examen WHERE id = @solicitud_id AND paciente_id = @paciente_id)
            THROW 50050, N'La solicitud no pertenece al paciente.', 1;
        IF @indicaciones_json IS NOT NULL AND ISJSON(@indicaciones_json) <> 1
            THROW 50021, N'Formato JSON de indicaciones inválido.', 1;

        SET @fecha_inicio = COALESCE(@fecha_inicio, CAST(dbo.fn_ahora_local() AS DATE));

        BEGIN TRAN;
            INSERT INTO clinica.tratamientos (paciente_id, medico_id, solicitud_id, diagnostico, cie10, descripcion,
                                              fecha_inicio, fecha_fin)
            VALUES (@paciente_id, @medico_id, @solicitud_id, @diagnostico, @cie10, @descripcion, @fecha_inicio, @fecha_fin);
            SET @tratamiento_id = SCOPE_IDENTITY();

            IF @indicaciones_json IS NOT NULL
                INSERT INTO clinica.tratamiento_indicaciones (tratamiento_id, medicamento, dosis, frecuencia, duracion_dias, via, indicaciones)
                SELECT @tratamiento_id, j.medicamento, j.dosis, j.frecuencia, j.duracion_dias, COALESCE(j.via, 'ORAL'), j.indicaciones
                FROM OPENJSON(@indicaciones_json)
                     WITH (medicamento NVARCHAR(150) '$.medicamento', dosis NVARCHAR(60) '$.dosis',
                           frecuencia NVARCHAR(60) '$.frecuencia', duracion_dias SMALLINT '$.duracion_dias',
                           via VARCHAR(20) '$.via', indicaciones NVARCHAR(500) '$.indicaciones') j;

            DECLARE @vars NVARCHAR(MAX) =
                (SELECT @diagnostico AS diagnostico, CONCAT(m.nombres, N' ', m.apellidos) AS medico
                 FROM clinica.medicos m WHERE m.id = @medico_id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            EXEC notificaciones.sp_encolar_paciente 'TRATAMIENTO_ASIGNADO', @paciente_id, @vars, 'TRATAMIENTO', @tratamiento_id;
        COMMIT;

        SELECT @tratamiento_id AS tratamiento_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE clinica.sp_registrar_seguimiento
    @tratamiento_id INT,
    @medico_id      INT,
    @nota           NVARCHAR(2000),
    @evolucion      VARCHAR(12),
    @nuevo_estado   VARCHAR(12) = NULL     -- ACTIVO / FINALIZADO / SUSPENDIDO
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @estado VARCHAR(12);
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM clinica.medicos WHERE id = @medico_id AND activo = 1)
            THROW 50050, N'Médico inválido.', 1;

        BEGIN TRAN;
            SELECT @estado = estado FROM clinica.tratamientos WITH (UPDLOCK, ROWLOCK) WHERE id = @tratamiento_id;
            IF @estado IS NULL THROW 50050, N'Tratamiento no encontrado.', 1;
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

/* =====================================================================
   REPLICACIÓN: lectura incremental del outbox por destino
   Flujo del worker (Python, contenedor Docker):
     1) EXEC replicacion.sp_obtener_pendientes 'SUPABASE', 100
     2) upsert en Supabase / insert en MongoDB
     3) EXEC replicacion.sp_marcar_sincronizado 'SUPABASE', '[1,2,3]'
        o replicacion.sp_marcar_error por cada fallo
     4) EXEC replicacion.sp_registrar_ejecucion (evidencia real de ejecución)
   ===================================================================== */
CREATE OR ALTER PROCEDURE replicacion.sp_obtener_pendientes
    @destino        VARCHAR(20),
    @lote           INT = 100,
    @max_intentos   INT = 5,
    @lease_segundos INT = 120
AS
BEGIN
    SET NOCOUNT ON;
    IF @destino NOT IN ('SUPABASE','MONGO') THROW 50060, N'Destino de replicación inválido.', 1;

    IF @destino = 'SUPABASE'
    BEGIN
        ;WITH c AS (
            SELECT TOP (@lote) *
            FROM replicacion.sync_outbox WITH (ROWLOCK, UPDLOCK, READPAST)
            WHERE (estado_supabase IN ('PENDIENTE','ERROR') AND intentos_supabase < @max_intentos)
               OR (estado_supabase = 'PROCESANDO' AND tomado_supabase_en < DATEADD(SECOND, -@lease_segundos, SYSUTCDATETIME()))
            ORDER BY id
        )
        UPDATE c SET estado_supabase = 'PROCESANDO', tomado_supabase_en = SYSUTCDATETIME()
        OUTPUT inserted.id AS outbox_id, inserted.entidad, inserted.entidad_id, inserted.operacion,
               inserted.payload, inserted.version_origen, inserted.created_at, inserted.intentos_supabase AS intentos;
    END
    ELSE
    BEGIN
        ;WITH c AS (
            SELECT TOP (@lote) *
            FROM replicacion.sync_outbox WITH (ROWLOCK, UPDLOCK, READPAST)
            WHERE (estado_mongo IN ('PENDIENTE','ERROR') AND intentos_mongo < @max_intentos)
               OR (estado_mongo = 'PROCESANDO' AND tomado_mongo_en < DATEADD(SECOND, -@lease_segundos, SYSUTCDATETIME()))
            ORDER BY id
        )
        UPDATE c SET estado_mongo = 'PROCESANDO', tomado_mongo_en = SYSUTCDATETIME()
        OUTPUT inserted.id AS outbox_id, inserted.entidad, inserted.entidad_id, inserted.operacion,
               inserted.payload, inserted.version_origen, inserted.created_at, inserted.intentos_mongo AS intentos;
    END
END;
GO

-- @ids_json: '[15,16,17]'
CREATE OR ALTER PROCEDURE replicacion.sp_marcar_sincronizado
    @destino  VARCHAR(20),
    @ids_json NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @destino NOT IN ('SUPABASE','MONGO') THROW 50060, N'Destino de replicación inválido.', 1;
    IF ISJSON(@ids_json) <> 1 THROW 50021, N'Lista de ids inválida.', 1;
    DECLARE @marca BIGINT;

    BEGIN TRAN;
        IF @destino = 'SUPABASE'
        BEGIN
            UPDATE o SET estado_supabase = 'OK', sync_supabase_en = SYSUTCDATETIME(), error_supabase = NULL,
                         intentos_supabase = intentos_supabase + 1
            FROM replicacion.sync_outbox o
            JOIN OPENJSON(@ids_json) j ON o.id = CAST(j.value AS BIGINT);

            -- Marca de agua: último id tal que todos los anteriores ya fueron procesados
            SELECT @marca = COALESCE((SELECT MIN(id) - 1 FROM replicacion.sync_outbox
                                      WHERE estado_supabase IN ('PENDIENTE','PROCESANDO','ERROR')),
                                     (SELECT MAX(id) FROM replicacion.sync_outbox), 0);
        END
        ELSE
        BEGIN
            UPDATE o SET estado_mongo = 'OK', sync_mongo_en = SYSUTCDATETIME(), error_mongo = NULL,
                         intentos_mongo = intentos_mongo + 1
            FROM replicacion.sync_outbox o
            JOIN OPENJSON(@ids_json) j ON o.id = CAST(j.value AS BIGINT);

            SELECT @marca = COALESCE((SELECT MIN(id) - 1 FROM replicacion.sync_outbox
                                      WHERE estado_mongo IN ('PENDIENTE','PROCESANDO','ERROR')),
                                     (SELECT MAX(id) FROM replicacion.sync_outbox), 0);
        END

        UPDATE replicacion.sync_checkpoint SET ultimo_id = @marca, ultima_ejecucion = SYSUTCDATETIME()
        WHERE destino = @destino;
        IF @@ROWCOUNT = 0
            INSERT INTO replicacion.sync_checkpoint (destino, ultimo_id, ultima_ejecucion)
            VALUES (@destino, @marca, SYSUTCDATETIME());
    COMMIT;

    SELECT @destino AS destino, @marca AS checkpoint_id;
END;
GO

CREATE OR ALTER PROCEDURE replicacion.sp_marcar_error
    @destino      VARCHAR(20),
    @outbox_id    BIGINT,
    @error        NVARCHAR(1000),
    @max_intentos INT = 5
AS
BEGIN
    SET NOCOUNT ON;
    IF @destino NOT IN ('SUPABASE','MONGO') THROW 50060, N'Destino de replicación inválido.', 1;

    IF @destino = 'SUPABASE'
        UPDATE replicacion.sync_outbox
        SET intentos_supabase = intentos_supabase + 1, error_supabase = @error,
            estado_supabase = CASE WHEN intentos_supabase + 1 >= @max_intentos THEN 'FALLIDO' ELSE 'ERROR' END
        WHERE id = @outbox_id;
    ELSE
        UPDATE replicacion.sync_outbox
        SET intentos_mongo = intentos_mongo + 1, error_mongo = @error,
            estado_mongo = CASE WHEN intentos_mongo + 1 >= @max_intentos THEN 'FALLIDO' ELSE 'ERROR' END
        WHERE id = @outbox_id;
END;
GO

CREATE OR ALTER PROCEDURE replicacion.sp_registrar_ejecucion
    @destino          VARCHAR(20),
    @inicio           DATETIME2(3),
    @fin              DATETIME2(3),
    @leidos           INT,
    @exitosos         INT,
    @fallidos         INT,
    @desde_outbox_id  BIGINT        = NULL,
    @hasta_outbox_id  BIGINT        = NULL,
    @mensaje          NVARCHAR(1000) = NULL,
    @instancia_worker VARCHAR(50)    = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO replicacion.sync_ejecuciones (destino, instancia_worker, inicio, fin, leidos, exitosos, fallidos,
                                              desde_outbox_id, hasta_outbox_id, estado, mensaje)
    VALUES (@destino, @instancia_worker, @inicio, @fin, @leidos, @exitosos, @fallidos, @desde_outbox_id, @hasta_outbox_id,
            CASE WHEN @leidos = 0 THEN 'SIN_DATOS'
                 WHEN @fallidos = 0 THEN 'OK'
                 WHEN @exitosos = 0 THEN 'ERROR'
                 ELSE 'PARCIAL' END,
            @mensaje);
    SELECT SCOPE_IDENTITY() AS ejecucion_id;
END;
GO

-- Vuelve a poner en cola FALLIDOS (tras corregir la causa) para un destino
CREATE OR ALTER PROCEDURE replicacion.sp_reintentar_fallidos
    @destino VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    IF @destino = 'SUPABASE'
        UPDATE replicacion.sync_outbox SET estado_supabase = 'PENDIENTE', intentos_supabase = 0
        WHERE estado_supabase IN ('FALLIDO','ERROR');
    ELSE IF @destino = 'MONGO'
        UPDATE replicacion.sync_outbox SET estado_mongo = 'PENDIENTE', intentos_mongo = 0
        WHERE estado_mongo IN ('FALLIDO','ERROR');
    ELSE
        THROW 50060, N'Destino de replicación inválido.', 1;
    SELECT @@ROWCOUNT AS reencolados;
END;
GO

-- Carga inicial / resincronización completa (genera eventos del estado actual)
CREATE OR ALTER PROCEDURE replicacion.sp_reencolar_todo
    @entidad VARCHAR(20) = NULL   -- NULL = todas
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @total INT = 0;
    BEGIN TRAN;
        IF @entidad IS NULL OR @entidad = 'INFO_LAB'
        BEGIN
            INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
            SELECT 'INFO_LAB', id, 'U', replicacion.fn_json_info_lab(id), CAST(row_ver AS BIGINT) FROM laboratorio.info_laboratorio;
            SET @total += @@ROWCOUNT;
        END
        IF @entidad IS NULL OR @entidad = 'TIPO_EXAMEN'
        BEGIN
            INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
            SELECT 'TIPO_EXAMEN', id, 'U', replicacion.fn_json_tipo_examen(id), CAST(row_ver AS BIGINT) FROM laboratorio.tipos_examen;
            SET @total += @@ROWCOUNT;
        END
        IF @entidad IS NULL OR @entidad = 'PACIENTE'
        BEGIN
            INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
            SELECT 'PACIENTE', id, 'U', replicacion.fn_json_paciente(id), CAST(row_ver AS BIGINT) FROM clinica.pacientes;
            SET @total += @@ROWCOUNT;
        END
        IF @entidad IS NULL OR @entidad = 'CITA'
        BEGIN
            INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
            SELECT 'CITA', id, 'U', replicacion.fn_json_cita(id), CAST(row_ver AS BIGINT) FROM agenda.citas;
            SET @total += @@ROWCOUNT;
        END
        IF @entidad IS NULL OR @entidad = 'RESULTADO'
        BEGIN
            INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
            SELECT 'RESULTADO', id, 'U', replicacion.fn_json_resultado(id), CAST(row_ver AS BIGINT)
            FROM laboratorio.resultados WHERE estado IN ('PUBLICADO','CORREGIDO');
            SET @total += @@ROWCOUNT;
        END
        IF @entidad IS NULL OR @entidad = 'TRATAMIENTO'
        BEGIN
            INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen)
            SELECT 'TRATAMIENTO', id, 'U', replicacion.fn_json_tratamiento(id), CAST(row_ver AS BIGINT) FROM clinica.tratamientos;
            SET @total += @@ROWCOUNT;
        END
        IF @entidad IS NULL OR @entidad = 'PAGO'
        BEGIN
            INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload, version_origen, estado_supabase)
            SELECT 'PAGO', id, 'U', replicacion.fn_json_pago(id), CAST(row_ver AS BIGINT), 'NO_APLICA' FROM pagos.pagos;
            SET @total += @@ROWCOUNT;
        END
    COMMIT;
    SELECT @total AS eventos_encolados;
END;
GO

-- Auditoría hacia MongoDB: lectura incremental por id (checkpoint MONGO_AUDITORIA)
CREATE OR ALTER PROCEDURE replicacion.sp_obtener_auditoria_pendiente
    @lote INT = 500
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @desde BIGINT = COALESCE((SELECT ultimo_id FROM replicacion.sync_checkpoint WHERE destino = 'MONGO_AUDITORIA'), 0);
    SELECT TOP (@lote) id AS auditoria_id, tabla, registro_id, accion, usuario_app, instancia_api, usuario_bd,
           valores_antes, valores_despues, created_at
    FROM auditoria.auditoria_cambios
    WHERE id > @desde
    ORDER BY id;
END;
GO

CREATE OR ALTER PROCEDURE replicacion.sp_confirmar_auditoria
    @hasta_id BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE replicacion.sync_checkpoint
    SET ultimo_id = CASE WHEN @hasta_id > ultimo_id THEN @hasta_id ELSE ultimo_id END,
        ultima_ejecucion = SYSUTCDATETIME()
    WHERE destino = 'MONGO_AUDITORIA';
    IF @@ROWCOUNT = 0
        INSERT INTO replicacion.sync_checkpoint (destino, ultimo_id, ultima_ejecucion)
        VALUES ('MONGO_AUDITORIA', @hasta_id, SYSUTCDATETIME());
END;
GO

/* =====================================================================
   AUDITORÍA / OPERACIÓN: logs, salud y health check para failover
   ===================================================================== */
CREATE OR ALTER PROCEDURE auditoria.sp_registrar_log
    @nivel          VARCHAR(8),
    @origen         VARCHAR(30),
    @mensaje        NVARCHAR(1000),
    @endpoint       NVARCHAR(200) = NULL,
    @metodo_http    VARCHAR(7)    = NULL,
    @status_code    SMALLINT      = NULL,
    @duracion_ms    INT           = NULL,
    @usuario_id     INT           = NULL,
    @correlation_id VARCHAR(64)   = NULL,
    @detalle        NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO auditoria.log_eventos (nivel, origen, endpoint, metodo_http, status_code, duracion_ms,
                                       usuario_id, correlation_id, mensaje, detalle)
    VALUES (@nivel, @origen, @endpoint, @metodo_http, @status_code, @duracion_ms,
            @usuario_id, @correlation_id, @mensaje, @detalle);
END;
GO

CREATE OR ALTER PROCEDURE auditoria.sp_registrar_health
    @componente    VARCHAR(30),
    @estado        VARCHAR(10),
    @latencia_ms   INT           = NULL,
    @detalle       NVARCHAR(500) = NULL,
    @reportado_por VARCHAR(30)   = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO auditoria.health_status (componente, estado, latencia_ms, detalle, reportado_por)
    VALUES (@componente, @estado, @latencia_ms, @detalle, @reportado_por);
END;
GO

-- Usado por las APIs Flask (y health probes) para decidir si operar sobre Azure SQL o Supabase
CREATE OR ALTER PROCEDURE dbo.sp_health_check
AS
BEGIN
    SET NOCOUNT ON;
    SELECT 'UP' AS estado, DB_NAME() AS base_datos, SYSUTCDATETIME() AS hora_utc,
           (SELECT COUNT(*) FROM replicacion.sync_outbox WHERE estado_supabase IN ('PENDIENTE','ERROR')) AS pendientes_supabase,
           (SELECT COUNT(*) FROM replicacion.sync_outbox WHERE estado_mongo    IN ('PENDIENTE','ERROR')) AS pendientes_mongo;
END;
GO

/* =====================================================================
   CATÁLOGO DE EXÁMENES (administración desde el sistema transaccional)
   La API no tiene permisos de escritura directa sobre las tablas: todo cambio pasa por estos SP.
   Los triggers de auditoría y outbox publican el TIPO_EXAMEN completo hacia Supabase y MongoDB.
     50070 tipo de examen no encontrado   50071 código de examen duplicado   50072 categoría inválida
     50073 parámetro no encontrado        50074 parámetro con resultados     50075 parámetro duplicado
     50076 rango de referencia inválido
   ===================================================================== */
CREATE OR ALTER PROCEDURE laboratorio.sp_guardar_categoria_examen
    @categoria_id INT           = NULL,     -- NULL = crear
    @nombre       NVARCHAR(100),
    @descripcion  NVARCHAR(250) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF EXISTS (SELECT 1 FROM laboratorio.categorias_examen
               WHERE nombre = @nombre AND (@categoria_id IS NULL OR id <> @categoria_id))
        THROW 50072, N'Ya existe una categoría con ese nombre.', 1;
    IF @categoria_id IS NULL
    BEGIN
        INSERT INTO laboratorio.categorias_examen (nombre, descripcion) VALUES (@nombre, @descripcion);
        SET @categoria_id = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        UPDATE laboratorio.categorias_examen SET nombre = @nombre, descripcion = @descripcion WHERE id = @categoria_id;
        IF @@ROWCOUNT = 0 THROW 50072, N'Categoría no encontrada.', 1;
    END
    SELECT id AS categoria_id, nombre, descripcion FROM laboratorio.categorias_examen WHERE id = @categoria_id;
END;
GO

CREATE OR ALTER PROCEDURE laboratorio.sp_guardar_tipo_examen
    @tipo_examen_id       INT            = NULL,   -- NULL = crear
    @codigo               VARCHAR(20),
    @nombre               NVARCHAR(150),
    @categoria_id         INT,
    @precio               DECIMAL(10,2),
    @tipo_muestra         NVARCHAR(50),
    @requiere_ayuno       BIT            = 0,
    @tiempo_entrega_horas INT            = 24,
    @activo               BIT            = 1,
    @descripcion          NVARCHAR(500)  = NULL,
    @preparacion          NVARCHAR(500)  = NULL,
    @row_ver              BINARY(8)      = NULL    -- If-Match (control optimista al editar)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM laboratorio.categorias_examen WHERE id = @categoria_id)
                THROW 50072, N'La categoría indicada no existe.', 1;
            IF EXISTS (SELECT 1 FROM laboratorio.tipos_examen WITH (UPDLOCK, HOLDLOCK)
                       WHERE codigo = @codigo AND (@tipo_examen_id IS NULL OR id <> @tipo_examen_id))
                THROW 50071, N'Ya existe un examen con ese código.', 1;

            IF @tipo_examen_id IS NULL
            BEGIN
                INSERT INTO laboratorio.tipos_examen (codigo, nombre, categoria_id, descripcion, precio, tipo_muestra,
                                                      requiere_ayuno, preparacion, tiempo_entrega_horas, activo)
                VALUES (@codigo, @nombre, @categoria_id, @descripcion, @precio, @tipo_muestra,
                        @requiere_ayuno, @preparacion, @tiempo_entrega_horas, @activo);
                SET @tipo_examen_id = SCOPE_IDENTITY();
            END
            ELSE
            BEGIN
                DECLARE @rv BINARY(8);
                SELECT @rv = row_ver FROM laboratorio.tipos_examen WITH (UPDLOCK, ROWLOCK) WHERE id = @tipo_examen_id;
                IF @rv IS NULL THROW 50070, N'Tipo de examen no encontrado.', 1;
                IF @row_ver IS NOT NULL AND @row_ver <> @rv
                    THROW 50020, N'El examen fue modificado por otro usuario. Recargue e intente nuevamente.', 1;
                UPDATE laboratorio.tipos_examen
                SET codigo = @codigo, nombre = @nombre, categoria_id = @categoria_id, descripcion = @descripcion,
                    precio = @precio, tipo_muestra = @tipo_muestra, requiere_ayuno = @requiere_ayuno,
                    preparacion = @preparacion, tiempo_entrega_horas = @tiempo_entrega_horas, activo = @activo,
                    updated_at = SYSUTCDATETIME()
                WHERE id = @tipo_examen_id;
            END
        COMMIT;
        SELECT id AS tipo_examen_id, codigo, row_ver FROM laboratorio.tipos_examen WHERE id = @tipo_examen_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE laboratorio.sp_guardar_parametro_examen
    @tipo_examen_id   INT,
    @nombre           NVARCHAR(100),
    @parametro_id     INT            = NULL,   -- NULL = crear
    @unidad           NVARCHAR(30)   = NULL,
    @valor_min        DECIMAL(12,4)  = NULL,
    @valor_max        DECIMAL(12,4)  = NULL,
    @referencia_texto NVARCHAR(150)  = NULL,
    @orden            SMALLINT       = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        IF @valor_min IS NOT NULL AND @valor_max IS NOT NULL AND @valor_min > @valor_max
            THROW 50076, N'El valor mínimo no puede ser mayor que el máximo.', 1;
        IF @valor_min IS NULL AND @valor_max IS NULL AND NULLIF(LTRIM(@referencia_texto), N'') IS NULL
            THROW 50076, N'Indique un rango numérico o un valor de referencia en texto.', 1;
        BEGIN TRAN;
            -- Bloquea el examen: serializa cambios concurrentes sobre sus parámetros
            IF NOT EXISTS (SELECT 1 FROM laboratorio.tipos_examen WITH (UPDLOCK, ROWLOCK) WHERE id = @tipo_examen_id)
                THROW 50070, N'Tipo de examen no encontrado.', 1;
            IF EXISTS (SELECT 1 FROM laboratorio.parametros_examen
                       WHERE tipo_examen_id = @tipo_examen_id AND nombre = @nombre
                         AND (@parametro_id IS NULL OR id <> @parametro_id))
                THROW 50075, N'El examen ya tiene un parámetro con ese nombre.', 1;
            IF @parametro_id IS NULL
            BEGIN
                INSERT INTO laboratorio.parametros_examen (tipo_examen_id, nombre, unidad, valor_min, valor_max, referencia_texto, orden)
                VALUES (@tipo_examen_id, @nombre, @unidad, @valor_min, @valor_max, @referencia_texto,
                        COALESCE(@orden, (SELECT ISNULL(MAX(orden), 0) + 1 FROM laboratorio.parametros_examen
                                          WHERE tipo_examen_id = @tipo_examen_id)));
                SET @parametro_id = SCOPE_IDENTITY();
            END
            ELSE
            BEGIN
                UPDATE laboratorio.parametros_examen
                SET nombre = @nombre, unidad = @unidad, valor_min = @valor_min, valor_max = @valor_max,
                    referencia_texto = @referencia_texto, orden = COALESCE(@orden, orden)
                WHERE id = @parametro_id AND tipo_examen_id = @tipo_examen_id;
                IF @@ROWCOUNT = 0 THROW 50073, N'Parámetro no encontrado en este examen.', 1;
            END
            -- El cambio de parámetros es un cambio del examen (nueva versión para replicación/ETag)
            UPDATE laboratorio.tipos_examen SET updated_at = SYSUTCDATETIME() WHERE id = @tipo_examen_id;
        COMMIT;
        SELECT @parametro_id AS parametro_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE laboratorio.sp_eliminar_parametro_examen
    @tipo_examen_id INT,
    @parametro_id   INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM laboratorio.parametros_examen WITH (UPDLOCK, HOLDLOCK)
                           WHERE id = @parametro_id AND tipo_examen_id = @tipo_examen_id)
                THROW 50073, N'Parámetro no encontrado en este examen.', 1;
            IF EXISTS (SELECT 1 FROM laboratorio.resultado_valores WHERE parametro_id = @parametro_id)
                THROW 50074, N'El parámetro ya tiene resultados registrados; edítelo en lugar de eliminarlo.', 1;
            DELETE FROM laboratorio.parametros_examen WHERE id = @parametro_id;
            UPDATE laboratorio.tipos_examen SET updated_at = SYSUTCDATETIME() WHERE id = @tipo_examen_id;
        COMMIT;
        SELECT @parametro_id AS parametro_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

PRINT 'Script 05 completado: procedimientos almacenados creados.';
GO
