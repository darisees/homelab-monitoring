#!/usr/bin/env bash
# Membuktikan backup bisa dipakai, tanpa menyentuh data asli.
# Backup baru dipulihkan ke salinan terpisah (project homelab-test), lalu isinya dibandingkan.
set -euo pipefail
cd "$(dirname "$0")/.."

test_env() { COMPOSE_PROJECT_NAME=homelab-test "$@"; }
cleanup() { test_env docker compose down -v --remove-orphans >/dev/null 2>&1 || true; }
trap cleanup EXIT

counts() {
  docker compose exec -T postgres sh -c 'psql -At -F " " -U "$POSTGRES_USER" -d "$N8N_DB_NAME"' <<'SQL'
SELECT 'tabel', count(*) FROM information_schema.tables WHERE table_schema = 'public';
SELECT 'migrasi', count(*) FROM migrations;
SELECT 'pengguna', count(*) FROM "user";
SELECT 'workflow', count(*) FROM workflow_entity;
SELECT 'kredensial', count(*) FROM credentials_entity;
SQL
}

cleanup
docker compose exec -T backup backup.sh once
before=$(counts)

start=$SECONDS
test_env ./scripts/restore.sh --yes
after=$(test_env counts)

echo
echo "Data asli:"; echo "$before"
echo "Hasil restore:"; echo "$after"
[ "$before" = "$after" ] || { echo "GAGAL: isinya berbeda" >&2; exit 1; }
echo "LULUS: isi sama dan n8n menyala dari hasil restore ($((SECONDS - start)) detik)"
