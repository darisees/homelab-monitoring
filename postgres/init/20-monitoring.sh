#!/bin/sh
# Akun untuk postgres-exporter. pg_monitor hanya boleh membaca statistik, bukan isi tabel.
# Aman dijalankan ulang. Untuk database yang sudah terlanjur ada:
#   docker compose exec postgres sh /docker-entrypoint-initdb.d/20-monitoring.sh
set -eu

psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres -v pass="$MONITOR_DB_PASSWORD" <<'SQL'
SELECT 'CREATE ROLE monitor' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'monitor') \gexec
ALTER ROLE monitor LOGIN PASSWORD :'pass' CONNECTION LIMIT 5;
GRANT pg_monitor TO monitor;
SQL
