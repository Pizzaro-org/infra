#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
k() { kubectl --context kind-pizzaro -n pizzaro "$@"; }
primary=$(k get cluster.postgresql.cnpg.io pizzaro-postgres -o jsonpath='{.status.currentPrimary}')
for item in catalog:catalog:menu_sections,menu_items order:orders:Order user:users:User auth:auth:AdminUser,otp_codes; do
  IFS=: read -r service db expected <<<"$item"
  psql_db() { k exec -i "$primary" -c postgres -- psql -X -v ON_ERROR_STOP=1 -d "$db" "$@"; }
  tables=$(psql_db -Atc "select string_agg(tablename,',' order by tablename collate \"C\") from pg_tables where schemaname='public'" </dev/null)
  if [[ -z "$tables" ]]; then
    { echo "SET LOCAL ROLE ${db}_app;"; cat "$service-service/migrations/001_init.sql"; } | psql_db -1 -f -
  elif [[ ",$tables," != *",${expected%%,*},"* || ",$tables," != *",${expected##*,},"* ]]; then
    echo "Unexpected schema in $db; check manually" >&2; exit 1
  fi
done
