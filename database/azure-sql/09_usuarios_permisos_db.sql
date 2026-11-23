/* =====================================================================
   Script 09: Seguridad a nivel de base de datos (mínimo privilegio)
   Azure SQL Database usa USUARIOS CONTENIDOS (no requieren login en master).
   Las contraseñas NO se versionan: se pasan como variables sqlcmd
   (-v PWD_APP_API=... PWD_SYNC_WORKER=... PWD_REPORTE_RO=...) y se guardan
   en Azure Key Vault / variables de entorno de los contenedores Docker.

   Recomendaciones complementarias (portal de Azure):
   - Firewall del servidor: permitir SOLO las IP públicas de VM1 y VM2
     (o Private Endpoint / regla de red virtual). Desactivar
     "Allow Azure services and resources to access this server" si no se usa.
   - Conexiones con Encrypt=yes;TrustServerCertificate=no (TLS 1.2).
   - Habilitar Auditing y Microsoft Defender for SQL.
   - El usuario administrador del servidor no se usa en las APIs.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------- Roles de base de datos ---------- */
IF DATABASE_PRINCIPAL_ID('rol_api') IS NULL         CREATE ROLE rol_api;
IF DATABASE_PRINCIPAL_ID('rol_sync_worker') IS NULL CREATE ROLE rol_sync_worker;
GO

/* rol_api: APIs Flask (4 instancias). Solo ejecuta procedimientos y lee vistas/tablas.
   No puede modificar tablas directamente ni ejecutar DDL. */
GRANT EXECUTE ON SCHEMA::seguridad      TO rol_api;
GRANT EXECUTE ON SCHEMA::agenda         TO rol_api;
GRANT EXECUTE ON SCHEMA::laboratorio    TO rol_api;
GRANT EXECUTE ON SCHEMA::clinica        TO rol_api;
GRANT EXECUTE ON SCHEMA::pagos          TO rol_api;
GRANT EXECUTE ON SCHEMA::notificaciones TO rol_api;
GRANT EXECUTE ON SCHEMA::auditoria      TO rol_api;
GRANT EXECUTE ON OBJECT::dbo.sp_health_check TO rol_api;

GRANT SELECT ON SCHEMA::agenda      TO rol_api;
GRANT SELECT ON SCHEMA::laboratorio TO rol_api;
GRANT SELECT ON SCHEMA::clinica     TO rol_api;
GRANT SELECT ON SCHEMA::pagos       TO rol_api;
GRANT SELECT ON SCHEMA::notificaciones TO rol_api;
GRANT SELECT ON OBJECT::seguridad.vw_usuarios_roles   TO rol_api;
GRANT SELECT ON OBJECT::seguridad.roles               TO rol_api;
GRANT SELECT ON OBJECT::seguridad.permisos            TO rol_api;
GRANT SELECT ON OBJECT::seguridad.rol_permisos        TO rol_api;
GRANT SELECT ON OBJECT::dbo.vw_dashboard_admin        TO rol_api;
GRANT SELECT ON OBJECT::replicacion.vw_estado_replicacion TO rol_api;
GRANT SELECT ON OBJECT::replicacion.sync_ejecuciones  TO rol_api;
GRANT SELECT ON OBJECT::auditoria.log_eventos         TO rol_api;   -- módulo de monitoreo del administrador
GRANT SELECT ON OBJECT::auditoria.auditoria_cambios   TO rol_api;
GRANT SELECT ON OBJECT::auditoria.accesos             TO rol_api;
GRANT SELECT ON OBJECT::auditoria.health_status       TO rol_api;

-- La tabla de usuarios (con password_hash) solo es accesible vía procedimientos
DENY SELECT ON OBJECT::seguridad.usuarios       TO rol_api;
DENY SELECT ON OBJECT::seguridad.refresh_tokens TO rol_api;
-- El procedimiento sin control de concurrencia solo existe para la prueba de la Fase VI
DENY EXECUTE ON OBJECT::agenda.sp_reservar_cita_sin_control TO rol_api;
GO

/* rol_sync_worker: proceso de replicación hacia Supabase y MongoDB Atlas */
GRANT EXECUTE ON SCHEMA::replicacion TO rol_sync_worker;
GRANT SELECT  ON SCHEMA::replicacion TO rol_sync_worker;
GRANT EXECUTE ON OBJECT::dbo.sp_health_check          TO rol_sync_worker;
GRANT EXECUTE ON OBJECT::auditoria.sp_registrar_log    TO rol_sync_worker;
GRANT EXECUTE ON OBJECT::auditoria.sp_registrar_health TO rol_sync_worker;
-- El notificador (Resend) puede ejecutarse en el mismo worker
GRANT EXECUTE ON OBJECT::notificaciones.sp_obtener_pendientes TO rol_sync_worker;
GRANT EXECUTE ON OBJECT::notificaciones.sp_marcar_enviada     TO rol_sync_worker;
GRANT EXECUTE ON OBJECT::notificaciones.sp_marcar_fallida     TO rol_sync_worker;
-- Job periódico de expiración de pagos no confirmados
GRANT EXECUTE ON OBJECT::pagos.sp_expirar_pagos_pendientes    TO rol_sync_worker;
GO

/* ---------- Usuarios contenidos ---------- */
IF DATABASE_PRINCIPAL_ID('app_api') IS NULL
    CREATE USER app_api WITH PASSWORD = '$(PWD_APP_API)';
IF DATABASE_PRINCIPAL_ID('sync_worker') IS NULL
    CREATE USER sync_worker WITH PASSWORD = '$(PWD_SYNC_WORKER)';
IF DATABASE_PRINCIPAL_ID('reporte_ro') IS NULL
    CREATE USER reporte_ro WITH PASSWORD = '$(PWD_REPORTE_RO)';
GO

ALTER ROLE rol_api         ADD MEMBER app_api;
ALTER ROLE rol_sync_worker ADD MEMBER sync_worker;
ALTER ROLE db_datareader   ADD MEMBER reporte_ro;   -- solo lectura (reportes / consultas de evidencia)
DENY SELECT ON OBJECT::seguridad.usuarios       TO reporte_ro;
DENY SELECT ON OBJECT::seguridad.refresh_tokens TO reporte_ro;
GO

/* ---------- Verificación de permisos efectivos ---------- */
SELECT pr.name AS principal, pr.type_desc, pe.state_desc, pe.permission_name,
       pe.class_desc,
       CASE pe.class WHEN 3 THEN SCHEMA_NAME(pe.major_id)
                     WHEN 1 THEN OBJECT_SCHEMA_NAME(pe.major_id) + '.' + OBJECT_NAME(pe.major_id)
                     ELSE DB_NAME() END AS objeto
FROM sys.database_permissions pe
JOIN sys.database_principals pr ON pr.principal_id = pe.grantee_principal_id
WHERE pr.name IN ('rol_api','rol_sync_worker','reporte_ro')
ORDER BY pr.name, pe.permission_name;

-- Prueba: como app_api no debe poder leer password_hash
-- EXECUTE AS USER = 'app_api';
--     SELECT TOP (1) password_hash FROM seguridad.usuarios;   -- error 229 (permiso denegado)
--     EXEC seguridad.sp_obtener_usuario_login N'admin@bioandes.test';  -- permitido
-- REVERT;
GO
