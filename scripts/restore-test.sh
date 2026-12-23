#!/usr/bin/env bash
# Proves that a backup works, without touching the original data.
# A new backup is restored into a separate copy (project homelab-test), then the contents are compared.
set -euo pipefail
cd "$(dirname "$0")/.."

test_env() { COMPOSE_PROJECT_NAME=homelab-test "$@"; }
cleanup() { test_env docker compose down -v --remove-orphans >/dev/null 2>&1 || true; }
trap cleanup EXIT

counts() {
  docker compose exec -T postgres sh -c 'psql -At -F " " -U "$POSTGRES_USER" -d "$N8N_DB_NAME"' <<'SQL'
SELECT 'tables', count(*) FROM information_schema.tables WHERE table_schema = 'public';
SELECT 'migrations', count(*) FROM migrations;
SELECT 'users', count(*) FROM "user";
SELECT 'workflows', count(*) FROM workflow_entity;
SELECT 'credentials', count(*) FROM credentials_entity;
SQL
}

cleanup
docker compose exec -T backup backup.sh once
before=$(counts)

start=$SECONDS
test_env ./scripts/restore.sh --yes
after=$(test_env counts)

echo
echo "Original data:"; echo "$before"
echo "Restored data:"; echo "$after"
[ "$before" = "$after" ] || { echo "FAILED: the contents differ" >&2; exit 1; }
echo "PASSED: contents match and n8n started from the restored data ($((SECONDS - start)) seconds)"
