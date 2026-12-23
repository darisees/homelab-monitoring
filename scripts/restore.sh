#!/usr/bin/env bash
# Restores the n8n database and files from a backup. Current n8n data is REPLACED.
#   ./scripts/restore.sh                    use the latest backup
#   ./scripts/restore.sh 20261223-190000    use a specific backup
#   ./scripts/restore.sh --yes [name]       skip the confirmation prompt
set -euo pipefail
cd "$(dirname "$0")/.."

yes=false
if [ "${1:-}" = "--yes" ]; then yes=true; shift; fi
name=${1:-$(find backups -mindepth 1 -maxdepth 1 -type d -name '20*' -printf '%f\n' | sort | tail -n 1)}
dir=backups/$name
[ -n "$name" ] && [ -f "$dir/SHA256SUMS" ] || { echo "Backup not found: ${name:-(none)}" >&2; exit 1; }

echo "Backup: $name"
(cd "$dir" && sha256sum --quiet -c SHA256SUMS) || { echo "Backup is corrupted, cancelled" >&2; exit 1; }

if ! $yes; then
  read -r -p "Current n8n data will be replaced. Type 'yes' to continue: " answer
  [ "$answer" = "yes" ] || { echo "Cancelled"; exit 1; }
fi

running=$(docker compose ps --services --status running)
if grep -qx n8n <<<"$running"; then
  echo "Saving the current state first"
  docker compose run --rm --no-deps -T -e BACKUP_KEEP=0 backup once </dev/null
fi

docker compose stop n8n n8n-runner backup
docker compose up -d --wait postgres

echo "Restoring the database"
docker compose exec -T postgres sh -c '
  psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres -v db="$N8N_DB_NAME" -v usr="$N8N_DB_USER"' <<'SQL'
DROP DATABASE IF EXISTS :"db" WITH (FORCE);
CREATE DATABASE :"db" OWNER :"usr";
REVOKE CONNECT ON DATABASE :"db" FROM PUBLIC;
SQL
docker compose exec -T postgres sh -c '
  pg_restore --exit-on-error --no-owner -U "$N8N_DB_USER" -d "$N8N_DB_NAME"' < "$dir/database.dump"

echo "Restoring n8n files"
docker compose run --rm --no-deps -T --entrypoint sh n8n -c '
  set -e
  cd /home/node/.n8n
  find . -mindepth 1 -maxdepth 1 ! -name config -exec rm -rf {} +
  tar -xzf -' < "$dir/n8n-files.tar.gz"

# Start whatever was running before. n8n is always started to confirm the result works.
# shellcheck disable=SC2086
docker compose up -d --wait n8n $running
echo "Restore finished: $name"
