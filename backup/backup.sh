#!/bin/sh
# Runs in the backup container.
#   backup.sh        check every hour, back up if the last backup is too old
#   backup.sh once   make one backup now
#   backup.sh check  succeed if the latest backup is recent enough (used by the healthcheck)
#
# A laptop is not always on, so the schedule uses the age of the last backup, not a fixed time.
set -eu

DIR=/backups
: "${BACKUP_INTERVAL_HOURS:=24}"
: "${BACKUP_KEEP:=7}"

# Folder names start with the date, so sorting by name also sorts by time.
list() { find "$DIR" -mindepth 1 -maxdepth 1 -type d -name '20*' | sort; }

# fresh HOURS: there is a complete backup younger than HOURS
fresh() {
  [ -n "$(find "$DIR" -mindepth 2 -maxdepth 2 -path "$DIR/20*" -name SHA256SUMS -mmin "-$(($1 * 60))")" ]
}

run_backup() {
  name=$(date +%Y%m%d-%H%M%S)
  tmp="$DIR/.partial-$name"
  rm -rf "$DIR"/.partial-*
  mkdir "$tmp"

  pg_dump -Fc -f "$tmp/database.dump"
  # The config file holds the encryption key, so it is left out on purpose. The key is in .env.
  tar -czf "$tmp/n8n-files.tar.gz" -C /n8n --exclude=./config --exclude=./crash.journal* .

  # Make sure both files are readable before calling the backup done.
  pg_restore --list "$tmp/database.dump" >/dev/null
  tar -tzf "$tmp/n8n-files.tar.gz" >/dev/null
  (cd "$tmp" && sha256sum database.dump n8n-files.tar.gz > SHA256SUMS)

  # Rename last, so 20* folders always hold complete backups.
  mv "$tmp" "$DIR/$name"
  echo "Backup finished: $name"

  # BACKUP_KEEP=0 means nothing is deleted.
  if [ "$BACKUP_KEEP" -gt 0 ]; then
    list | head -n "-$BACKUP_KEEP" | while IFS= read -r old; do
      rm -rf "$old"
      echo "Old backup deleted: ${old##*/}"
    done
  fi
}

case "${1:-loop}" in
  once) run_backup ;;
  check) fresh "$((BACKUP_INTERVAL_HOURS + 2))" ;;
  loop)
    trap 'exit 0' TERM INT
    while :; do
      if ! fresh "$BACKUP_INTERVAL_HOURS"; then
        # Runs as a separate process so one failure does not stop the schedule.
        "$0" once || echo "Backup FAILED, trying again in one hour" >&2
      fi
      sleep 3600 &
      wait $!
    done
    ;;
  *) echo "Usage: backup.sh [once|check]" >&2; exit 2 ;;
esac
