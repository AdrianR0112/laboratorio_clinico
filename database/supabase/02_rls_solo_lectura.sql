-- =====================================================================
-- SUPABASE – Script 02: roles, permisos y Row Level Security
--
--   sync_writer      -> usado SOLO por el worker de sincronización.
--                       Únicamente puede EJECUTAR contingencia.fn_aplicar_evento
--                       (SECURITY DEFINER); no escribe tablas directamente.
--   api_contingencia -> usado por las 4 APIs Flask cuando Azure SQL cae.
--                       Solo SELECT, sesión forzada a solo lectura.
--   anon / authenticated (roles públicos de Supabase) -> SIN acceso al esquema.
--
-- Reemplace <<...>> por contraseñas seguras (guardarlas en variables de entorno).
-- Cadena de conexión: usar el "Session pooler" o conexión directa con sslmode=require.
-- =====================================================================

-- ---------- Roles ----------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sync_writer') THEN
        CREATE ROLE sync_writer LOGIN PASSWORD '<<CAMBIAR_PASSWORD_SYNC_WRITER>>';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'api_contingencia') THEN
        CREATE ROLE api_contingencia LOGIN PASSWORD '<<CAMBIAR_PASSWORD_API_CONTINGENCIA>>';
    END IF;
END $$;

-- La sesión de las APIs siempre es de solo lectura (cualquier INSERT/UPDATE falla)
ALTER ROLE api_contingencia SET default_transaction_read_only = on;
ALTER ROLE api_contingencia SET statement_timeout = '5s';
ALTER ROLE sync_writer      SET statement_timeout = '30s';

-- ---------- Esquema: cerrar a los roles públicos de Supabase ----------
REVOKE ALL ON SCHEMA contingencia FROM PUBLIC;
REVOKE ALL ON ALL TABLES    IN SCHEMA contingencia FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA contingencia FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON SCHEMA contingencia FROM anon, authenticated';
        EXECUTE 'REVOKE ALL ON ALL TABLES IN SCHEMA contingencia FROM anon, authenticated';
        EXECUTE 'REVOKE ALL ON ALL FUNCTIONS IN SCHEMA contingencia FROM anon, authenticated';
    END IF;
END $$;

-- ---------- Permisos ----------
GRANT USAGE ON SCHEMA contingencia TO sync_writer, api_contingencia;

-- Worker: solo la función de aplicación de eventos (+ lectura para verificar consistencia)
GRANT EXECUTE ON FUNCTION contingencia.fn_aplicar_evento(BIGINT, TEXT, TEXT, JSONB, TEXT) TO sync_writer;
GRANT SELECT ON ALL TABLES IN SCHEMA contingencia TO sync_writer;

-- APIs: solo lectura de tablas, vistas y funciones de consulta
GRANT SELECT ON ALL TABLES IN SCHEMA contingencia TO api_contingencia;
GRANT EXECUTE ON FUNCTION contingencia.fn_resultados_por_paciente(INTEGER) TO api_contingencia;
GRANT EXECUTE ON FUNCTION contingencia.fn_resultados_por_cedula(VARCHAR)   TO api_contingencia;
GRANT EXECUTE ON FUNCTION contingencia.ts_utc(TEXT) TO api_contingencia, sync_writer;

-- ---------- Row Level Security ----------
-- Se habilita RLS en todas las tablas: sin política explícita nadie (excepto el
-- propietario/SECURITY DEFINER) puede leer o escribir.
ALTER TABLE contingencia.info_laboratorio_r  ENABLE ROW LEVEL SECURITY;
ALTER TABLE contingencia.tipos_examen_r      ENABLE ROW LEVEL SECURITY;
ALTER TABLE contingencia.pacientes_r         ENABLE ROW LEVEL SECURITY;
ALTER TABLE contingencia.citas_r             ENABLE ROW LEVEL SECURITY;
ALTER TABLE contingencia.resultados_r        ENABLE ROW LEVEL SECURITY;
ALTER TABLE contingencia.resultado_valores_r ENABLE ROW LEVEL SECURITY;
ALTER TABLE contingencia.tratamientos_r      ENABLE ROW LEVEL SECURITY;
ALTER TABLE contingencia.sync_log            ENABLE ROW LEVEL SECURITY;

-- Políticas de SOLO LECTURA para las APIs y el worker.
-- (La API ya filtra por el paciente autenticado en el JWT; RLS impide escrituras.)
DO $$
DECLARE t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['info_laboratorio_r','tipos_examen_r','pacientes_r','citas_r',
                             'resultados_r','resultado_valores_r','tratamientos_r','sync_log']
    LOOP
        EXECUTE format('DROP POLICY IF EXISTS lectura_contingencia ON contingencia.%I', t);
        EXECUTE format('CREATE POLICY lectura_contingencia ON contingencia.%I FOR SELECT TO api_contingencia, sync_writer USING (true)', t);
    END LOOP;
END $$;

-- Las vistas se ejecutan con permisos del invocador (respetan RLS)
ALTER VIEW contingencia.vw_resultados_paciente  SET (security_invoker = true);
ALTER VIEW contingencia.vw_citas_proximas       SET (security_invoker = true);
ALTER VIEW contingencia.vw_tratamientos_activos SET (security_invoker = true);
ALTER VIEW contingencia.vw_estado_sync          SET (security_invoker = true);

-- ---------- Verificación ----------
-- Conectado como api_contingencia, cualquier escritura falla con
-- "cannot execute INSERT in a read-only transaction". Desde el SQL Editor:
--   SET ROLE api_contingencia;
--   INSERT INTO contingencia.sync_log (outbox_id, entidad, entidad_id, operacion, aplicado) VALUES (-1,'X',0,'I',false);
--   -- -> permission denied for table sync_log
--   RESET ROLE;
SELECT schemaname, tablename, rowsecurity FROM pg_tables WHERE schemaname = 'contingencia' ORDER BY tablename;
SELECT schemaname, tablename, policyname, roles, cmd FROM pg_policies WHERE schemaname = 'contingencia';
