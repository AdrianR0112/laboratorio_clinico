#!/usr/bin/env bash
# Despliega (o re-despliega desde cero) la base de datos en Azure SQL.
# Uso:
#   export DB_SERVER=xxx.database.windows.net DB_DATABASE=... DB_USER=... SQLCMDPASSWORD='...'
#   export PWD_APP_API='...' PWD_SYNC_WORKER='...' PWD_REPORTE_RO='...'
#   ./desplegar_azure.sh            # 00..07 + 09
#   ./desplegar_azure.sh 05 06      # solo los scripts indicados
set -euo pipefail
cd "$(dirname "$0")/azure-sql"

: "${DB_SERVER:?}" "${DB_DATABASE:?}" "${DB_USER:?}" "${SQLCMDPASSWORD:?}"
scripts=("$@")
[ ${#scripts[@]} -eq 0 ] && scripts=(00 01 02 03 04 05 06 07 09)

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
