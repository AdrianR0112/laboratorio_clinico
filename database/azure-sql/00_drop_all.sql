/* =====================================================================
   Script 00: Limpieza completa (permite re-ejecutar 01..09 desde cero)
   ADVERTENCIA: elimina TODOS los objetos y datos de los esquemas del proyecto.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

DECLARE @schemas TABLE (nombre SYSNAME);
INSERT INTO @schemas VALUES ('seguridad'),('clinica'),('laboratorio'),('agenda'),
                            ('pagos'),('notificaciones'),('auditoria'),('replicacion');
DECLARE @sql NVARCHAR(MAX) = N'';

-- 1) Claves foráneas
SELECT @sql += N'ALTER TABLE ' + QUOTENAME(SCHEMA_NAME(t.schema_id)) + N'.' + QUOTENAME(t.name)
             + N' DROP CONSTRAINT ' + QUOTENAME(fk.name) + N';' + CHAR(10)
FROM sys.foreign_keys fk
JOIN sys.tables t ON t.object_id = fk.parent_object_id
WHERE SCHEMA_NAME(t.schema_id) IN (SELECT nombre FROM @schemas);
EXEC sys.sp_executesql @sql;

-- 2) Vistas, procedimientos y funciones
SET @sql = N'';
SELECT @sql += N'DROP ' + CASE o.type WHEN 'V' THEN N'VIEW' WHEN 'P' THEN N'PROCEDURE' ELSE N'FUNCTION' END
             + N' ' + QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) + N';' + CHAR(10)
FROM sys.objects o
WHERE o.type IN ('V','P','FN','IF','TF')
  AND (SCHEMA_NAME(o.schema_id) IN (SELECT nombre FROM @schemas)
       OR (SCHEMA_NAME(o.schema_id) = 'dbo' AND o.name IN ('sp_health_check','vw_dashboard_admin','fn_ahora_local')))
ORDER BY CASE o.type WHEN 'V' THEN 1 WHEN 'P' THEN 2 ELSE 3 END;  -- funciones al final (vistas/SP dependen de ellas)
EXEC sys.sp_executesql @sql;

-- 3) Tablas (los triggers se eliminan con ellas)
SET @sql = N'';
SELECT @sql += N'DROP TABLE ' + QUOTENAME(SCHEMA_NAME(t.schema_id)) + N'.' + QUOTENAME(t.name) + N';' + CHAR(10)
FROM sys.tables t
WHERE SCHEMA_NAME(t.schema_id) IN (SELECT nombre FROM @schemas);
EXEC sys.sp_executesql @sql;

-- 4) Secuencias
SET @sql = N'';
SELECT @sql += N'DROP SEQUENCE ' + QUOTENAME(SCHEMA_NAME(s.schema_id)) + N'.' + QUOTENAME(s.name) + N';' + CHAR(10)
FROM sys.sequences s
WHERE SCHEMA_NAME(s.schema_id) IN (SELECT nombre FROM @schemas);
EXEC sys.sp_executesql @sql;

-- 5) Esquemas
SET @sql = N'';
SELECT @sql += N'DROP SCHEMA ' + QUOTENAME(nombre) + N';' + CHAR(10)
FROM @schemas WHERE SCHEMA_ID(nombre) IS NOT NULL;
EXEC sys.sp_executesql @sql;
GO

-- 6) Objetos previos de ejercicios anteriores en dbo
IF OBJECT_ID(N'dbo.products_vm', N'V') IS NOT NULL DROP VIEW dbo.products_vm;
IF OBJECT_ID(N'dbo.Products', N'U')    IS NOT NULL DROP TABLE dbo.Products;
GO

-- 7) Usuarios contenidos creados en el script 09
IF DATABASE_PRINCIPAL_ID('app_api')     IS NOT NULL DROP USER app_api;
IF DATABASE_PRINCIPAL_ID('sync_worker') IS NOT NULL DROP USER sync_worker;
IF DATABASE_PRINCIPAL_ID('reporte_ro')  IS NOT NULL DROP USER reporte_ro;
IF DATABASE_PRINCIPAL_ID('rol_api')         IS NOT NULL DROP ROLE rol_api;
IF DATABASE_PRINCIPAL_ID('rol_sync_worker') IS NOT NULL DROP ROLE rol_sync_worker;
GO

PRINT 'Script 00 completado: base de datos limpia.';
GO
