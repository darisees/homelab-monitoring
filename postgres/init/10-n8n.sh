#!/bin/sh
# Hanya jalan sekali, saat volume PostgreSQL masih kosong.
# n8n mendapat akun sendiri yang bukan superuser.
set -eu

psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres \
  -v db="$N8N_DB_NAME" -v usr="$N8N_DB_USER" -v pass="$N8N_DB_PASSWORD" <<'SQL'
CREATE ROLE :"usr" LOGIN PASSWORD :'pass';
CREATE DATABASE :"db" OWNER :"usr";
REVOKE CONNECT ON DATABASE :"db" FROM PUBLIC;
SQL
