// =====================================================================
// MONGODB ATLAS – Replicación documental, auditoría y trazabilidad
// Ejecutar con mongosh:
//   mongosh "mongodb+srv://<cluster>.mongodb.net/" --username <usuario> --file colecciones.js
//
// Colecciones (el worker escribe aquí lo leído del outbox de Azure SQL):
//   eventos_replicados   1 documento por evento del outbox (todas las entidades). Idempotente por outbox_id.
//   resultados_documentos  documento vigente y completo de cada resultado (upsert por id_origen + versión).
//   pagos_trazabilidad   documento vigente de cada pago con su historial de eventos.
//   auditoria            copia de auditoria.auditoria_cambios (antes/después). Idempotente por auditoria_id.
//   eventos_sistema      logs de APIs/worker (errores, caídas, failover a Supabase, recuperación).
//   sync_trazabilidad    1 documento por ejecución del worker (lote, tiempos, éxitos, fallos).
// =====================================================================

db = db.getSiblingDB("laboratorio_clinico");

function crear(nombre, validator) {
  if (db.getCollectionNames().includes(nombre)) {
    db.runCommand({ collMod: nombre, validator, validationLevel: "moderate" });
    print(`Colección actualizada: ${nombre}`);
  } else {
    db.createCollection(nombre, { validator, validationLevel: "moderate" });
    print(`Colección creada: ${nombre}`);
  }
}

// ---------------------------------------------------------------------
// eventos_replicados: histórico inmutable de eventos (event log)
// ---------------------------------------------------------------------
crear("eventos_replicados", {
  $jsonSchema: {
    bsonType: "object",
    required: ["outbox_id", "entidad", "entidad_id", "operacion", "payload", "creado_en_origen", "replicado_en"],
    properties: {
      outbox_id:        { bsonType: ["long", "int"], description: "id de replicacion.sync_outbox (único)" },
      entidad:          { enum: ["PACIENTE", "CITA", "PAGO", "RESULTADO", "TRATAMIENTO", "TIPO_EXAMEN", "INFO_LAB", "SOLICITUD"] },
      entidad_id:       { bsonType: "int" },
      operacion:        { enum: ["I", "U", "D"] },
      version_origen:   { bsonType: ["long", "int", "null"] },
      payload:          { bsonType: "object" },
      creado_en_origen: { bsonType: "date" },
      replicado_en:     { bsonType: "date" },
      worker:           { bsonType: "string" }
    }
  }
});
db.eventos_replicados.createIndex({ outbox_id: 1 }, { unique: true, name: "ux_outbox_id" });
db.eventos_replicados.createIndex({ entidad: 1, entidad_id: 1, outbox_id: -1 }, { name: "ix_entidad" });
db.eventos_replicados.createIndex({ replicado_en: -1 }, { name: "ix_replicado_en" });

// ---------------------------------------------------------------------
// resultados_documentos: vista documental del resultado (valores y observaciones embebidos)
// ---------------------------------------------------------------------
crear("resultados_documentos", {
  $jsonSchema: {
    bsonType: "object",
    required: ["id_origen", "version_origen", "paciente_id", "paciente_cedula", "examen_codigo", "estado", "valores"],
    properties: {
      id_origen:       { bsonType: "int" },
      version_origen:  { bsonType: ["long", "int"] },
      paciente_id:     { bsonType: "int" },
      paciente_cedula: { bsonType: "string" },
      examen_codigo:   { bsonType: "string" },
      estado:          { enum: ["BORRADOR", "VALIDADO", "PUBLICADO", "CORREGIDO"] },
      valores: {
        bsonType: "array",
        items: {
          bsonType: "object",
          required: ["parametro_id", "parametro", "fuera_rango"],
          properties: {
            parametro_id:   { bsonType: "int" },
            parametro:      { bsonType: "string" },
            valor_numerico: { bsonType: ["double", "decimal", "int", "null"] },
            valor_texto:    { bsonType: ["string", "null"] },
            fuera_rango:    { bsonType: "bool" }
          }
        }
      },
      observaciones: { bsonType: "array" },
      historial_versiones: { bsonType: "array", description: "versiones anteriores (outbox_id, version, estado, fecha)" }
    }
  }
});
db.resultados_documentos.createIndex({ id_origen: 1 }, { unique: true, name: "ux_resultado" });
db.resultados_documentos.createIndex({ paciente_cedula: 1, fecha_resultado: -1 }, { name: "ix_paciente" });
db.resultados_documentos.createIndex({ "valores.fuera_rango": 1 }, { name: "ix_fuera_rango" });

// ---------------------------------------------------------------------
// pagos_trazabilidad
// ---------------------------------------------------------------------
crear("pagos_trazabilidad", {
  $jsonSchema: {
    bsonType: "object",
    required: ["id_origen", "version_origen", "codigo", "solicitud_id", "monto", "estado", "eventos"],
    properties: {
      id_origen:      { bsonType: "int" },
      version_origen: { bsonType: ["long", "int"] },
      codigo:         { bsonType: "string" },
      solicitud_id:   { bsonType: "int" },
      metodo:         { bsonType: "string" },
      monto:          { bsonType: ["double", "decimal", "int"] },
      estado:         { enum: ["PENDIENTE", "PROCESANDO", "APROBADO", "RECHAZADO", "EXPIRADO", "REEMBOLSADO"] },
      eventos:        { bsonType: "array" }
    }
  }
});
db.pagos_trazabilidad.createIndex({ id_origen: 1 }, { unique: true, name: "ux_pago" });
db.pagos_trazabilidad.createIndex({ estado: 1, updated_at: -1 }, { name: "ix_estado" });

// ---------------------------------------------------------------------
// auditoria: copia de auditoria.auditoria_cambios
// ---------------------------------------------------------------------
crear("auditoria", {
  $jsonSchema: {
    bsonType: "object",
    required: ["auditoria_id", "tabla", "registro_id", "accion", "fecha"],
    properties: {
      auditoria_id:    { bsonType: ["long", "int"] },
      tabla:           { bsonType: "string" },
      registro_id:     { bsonType: "int" },
      accion:          { enum: ["I", "U", "D"] },
      usuario_app:     { bsonType: ["string", "null"] },
      instancia_api:   { bsonType: ["string", "null"] },
      valores_antes:   { bsonType: ["object", "null"] },
      valores_despues: { bsonType: ["object", "null"] },
      fecha:           { bsonType: "date" }
    }
  }
});
db.auditoria.createIndex({ auditoria_id: 1 }, { unique: true, name: "ux_auditoria_id" });
db.auditoria.createIndex({ tabla: 1, registro_id: 1, fecha: -1 }, { name: "ix_tabla_registro" });

// ---------------------------------------------------------------------
// eventos_sistema: logs operativos (se conservan 90 días)
// ---------------------------------------------------------------------
crear("eventos_sistema", {
  $jsonSchema: {
    bsonType: "object",
    required: ["nivel", "origen", "mensaje", "fecha"],
    properties: {
      nivel:   { enum: ["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"] },
      origen:  { bsonType: "string", description: "api1..api4, sync_worker, nginx, soap" },
      tipo:    { bsonType: ["string", "null"], description: "FAILOVER_SUPABASE, RECUPERACION_AZURE, API_CAIDA, ..." },
      mensaje: { bsonType: "string" },
      detalle: { bsonType: ["object", "string", "null"] },
      fecha:   { bsonType: "date" }
    }
  }
});
db.eventos_sistema.createIndex({ fecha: 1 }, { expireAfterSeconds: 60 * 60 * 24 * 90, name: "ttl_90_dias" });
db.eventos_sistema.createIndex({ origen: 1, nivel: 1, fecha: -1 }, { name: "ix_origen_nivel" });

// ---------------------------------------------------------------------
// sync_trazabilidad: una entrada por ciclo del worker
// ---------------------------------------------------------------------
crear("sync_trazabilidad", {
  $jsonSchema: {
    bsonType: "object",
    required: ["destino", "inicio", "fin", "leidos", "exitosos", "fallidos"],
    properties: {
      destino:         { enum: ["SUPABASE", "MONGO", "MONGO_AUDITORIA"] },
      inicio:          { bsonType: "date" },
      fin:             { bsonType: "date" },
      leidos:          { bsonType: "int" },
      exitosos:        { bsonType: "int" },
      fallidos:        { bsonType: "int" },
      desde_outbox_id: { bsonType: ["long", "int", "null"] },
      hasta_outbox_id: { bsonType: ["long", "int", "null"] },
      errores:         { bsonType: "array" }
    }
  }
});
db.sync_trazabilidad.createIndex({ destino: 1, inicio: -1 }, { name: "ix_destino_inicio" });

// =====================================================================
// Consultas de verificación (evidencias)
// =====================================================================
print("\nConteo por colección:");
["eventos_replicados", "resultados_documentos", "pagos_trazabilidad", "auditoria", "eventos_sistema", "sync_trazabilidad"]
  .forEach(c => print(`  ${c}: ${db.getCollection(c).countDocuments()}`));

/*
// Eventos replicados por entidad (comparar con: SELECT entidad, COUNT(*) FROM replicacion.sync_outbox
//                                              WHERE estado_mongo = 'OK' GROUP BY entidad;  en Azure SQL)
db.eventos_replicados.aggregate([{ $group: { _id: "$entidad", total: { $sum: 1 }, ultimo: { $max: "$outbox_id" } } }]);

// Latencia de replicación Azure -> Mongo
db.eventos_replicados.aggregate([
  { $project: { entidad: 1, lat_ms: { $subtract: ["$replicado_en", "$creado_en_origen"] } } },
  { $group: { _id: "$entidad", promedio_ms: { $avg: "$lat_ms" }, max_ms: { $max: "$lat_ms" } } }
]);

// Historial completo de un pago (trazabilidad)
db.pagos_trazabilidad.find({ codigo: "PAG-000001" }, { _id: 0, codigo: 1, estado: 1, eventos: 1 });

// Resultados con valores fuera de rango
db.resultados_documentos.find({ "valores.fuera_rango": true }, { _id: 0, paciente_cedula: 1, examen_nombre: 1, "valores.$": 1 });

// Auditoría de un registro
db.auditoria.find({ tabla: "pagos.pagos", registro_id: 1 }).sort({ fecha: 1 });

// Eventos de failover registrados por las APIs
db.eventos_sistema.find({ tipo: { $in: ["FAILOVER_SUPABASE", "RECUPERACION_AZURE"] } }).sort({ fecha: -1 });
*/
