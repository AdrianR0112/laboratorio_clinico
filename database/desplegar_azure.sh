#!/usr/bin/env bash
# Despliega (o re-despliega desde cero) la base de datos en Azure SQL.
# Uso:
#   DB_USER=<administrador> ./desplegar_azure.sh        # 00..07 + 09 (pide la contraseña del administrador)
#   DB_USER=<administrador> ./desplegar_azure.sh 05 06  # solo los scripts indicados
# DB_SERVER, DB_DATABASE y las contraseñas de app_api / sync_worker / reporte_ro se toman de ../api/.env
# (DB_PASS, WORKER_DB_PASS, REPORTE_RO_PASS) si no están ya en el entorno.
set -euo pipefail
cd "$(dirname "$0")/azure-sql"

env_api="../../api/.env"
leer_env() { [ -f "$env_api" ] && grep -E "^$1=" "$env_api" | head -1 | cut -d= -f2- | tr -d '\r' || true; }
DB_SERVER="${DB_SERVER:-$(leer_env DB_SERVER)}"
DB_DATABASE="${DB_DATABASE:-$(leer_env DB_DATABASE)}"
PWD_APP_API="${PWD_APP_API:-$(leer_env DB_PASS)}"
PWD_SYNC_WORKER="${PWD_SYNC_WORKER:-$(leer_env WORKER_DB_PASS)}"
PWD_REPORTE_RO="${PWD_REPORTE_RO:-$(leer_env REPORTE_RO_PASS)}"
if [ -z "${DB_USER:-}" ]; then read -rp "Usuario administrador de Azure SQL: " DB_USER; fi
if [ -z "${SQLCMDPASSWORD:-}" ]; then read -rsp "Contraseña de ${DB_USER}: " SQLCMDPASSWORD; echo; fi
export SQLCMDPASSWORD

: "${DB_SERVER:?}" "${DB_DATABASE:?}" "${DB_USER:?}" "${SQLCMDPASSWORD:?}"
scripts=("$@")
[ ${#scripts[@]} -eq 0 ] && scripts=(00 01 02 03 04 05 06 07 09 10 11 12 13 14 15)

mkdir -p ../evidencias
log="../evidencias/despliegue_azure_$(date +%Y%m%d_%H%M%S).txt"
echo "Despliegue en ${DB_SERVER}/${DB_DATABASE} - $(date)" | tee "$log"

for s in "${scripts[@]}"; do
  f=$(ls ${s}_*.sql)
  echo "=== ${f}" | tee -a "$log"
  vars=()
  [ "$s" = "09" ] && vars=(-v "PWD_APP_API=${PWD_APP_API:?}" "PWD_SYNC_WORKER=${PWD_SYNC_WORKER:?}" "PWD_REPORTE_RO=${PWD_REPORTE_RO:?}")
  if ! sqlcmd -S "$DB_SERVER" -d "$DB_DATABASE" -U "$DB_USER" -I -b -l 60 -f 65001 -W "${vars[@]}" -i "$f" >> "$log" 2>&1; then
    echo "ERROR en ${f}. Ver ${log}" ; tail -20 "$log"; exit 1
  fi
done
echo "Despliegue completado. Evidencia: ${log}"
