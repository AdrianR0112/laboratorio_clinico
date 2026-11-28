# Arquitectura actual (entorno local de pruebas)

Una sola instancia de la API (las 4 instancias, Nginx, Azure Load Balancer, VMs, DuckDNS y HTTPS corresponden
a la etapa de arquitectura distribuida/despliegue, aún no implementada).

```mermaid
flowchart LR
    subgraph Clientes
      FL[Flutter web<br/>pacientes · médicos · laboratoristas<br/>localhost:5000]
      NG[Angular<br/>laboratoristas · médicos · administradores<br/>localhost:4200]
      EXT[Cliente SOAP externo<br/>zeep]
    end

    subgraph Docker local
      API[API Flask api1<br/>REST /api · SOAP /soap · Swagger /docs<br/>localhost:8000]
      WK[Worker<br/>replicación · correo · expiración de pagos]
    end

    subgraph Nube
      SQL[(Azure SQL Database<br/>principal · lectura/escritura)]
      SB[(Supabase PostgreSQL<br/>contingencia · solo lectura)]
      MG[(MongoDB Atlas<br/>eventos · documentos · auditoría)]
      RS[Resend<br/>correo]
      PG[Pasarela sandbox<br/>Stripe test / simulada]
    end

    FL -- HTTP/JSON + JWT --> API
    NG -- HTTP/JSON + JWT --> API
    EXT -- SOAP/XML + X-API-Key --> API
    API -- pyodbc · app_api --> SQL
    API -. Azure caído: lecturas .-> SB
    API -- checkout / webhook --> PG
    WK -- outbox · sync_worker --> SQL
    WK -- fn_aplicar_evento · sync_writer --> SB
    WK -- eventos / documentos --> MG
    WK -- cola de notificaciones --> RS
```

## Componentes

| Componente | Tecnología | Responsabilidad |
|---|---|---|
| Azure SQL | T-SQL, procedimientos, triggers | Fuente de verdad, reglas de negocio transaccionales, auditoría, outbox |
| API | Flask 3, gunicorn, pyodbc, psycopg | Servicios REST (auth, citas, exámenes, resultados, pagos, tratamientos, notificaciones, admin) y SOAP |
| Worker | Python | Replicación incremental (outbox → Supabase y MongoDB), correos Resend, expiración de pagos |
| Supabase | PostgreSQL 17, RLS | Réplica desnormalizada para consultas de contingencia |
| MongoDB Atlas | Colecciones con `$jsonSchema` | Copia documental, eventos, auditoría y trazabilidad |
| Flutter web | Dart, go_router, dio | Portal del paciente y vistas de médico/laboratorista |
| Angular | Angular, Material | Sistema transaccional: laboratorista, médico y administrador |

## Flujo de contingencia

1. La API detecta errores de conexión a Azure SQL (tras reintentos) y abre el *circuit breaker* durante 30 s.
2. Las lecturas permitidas se resuelven en Supabase y la respuesta lleva `X-Data-Source: supabase`.
3. Las escrituras responden `503 MODO_CONTINGENCIA`.
4. Al volver Azure SQL, la API regresa al modo normal y registra la recuperación en `auditoria.log_eventos`.

Evidencia: `docs/evidencias/contingencia_*.txt` (script `api/scripts/prueba_contingencia.ps1`).
