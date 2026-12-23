#!/bin/sh
# Jalan di container backup.
#   backup.sh        periksa tiap jam, buat backup kalau yang terakhir sudah terlalu lama
#   backup.sh once   buat satu backup sekarang
#   backup.sh check  sukses kalau backup terbaru masih segar (dipakai healthcheck)
#
# Laptop tidak selalu menyala, jadi jadwalnya memakai umur backup terakhir, bukan jam tetap.
set -eu

DIR=/backups
: "${BACKUP_INTERVAL_HOURS:=24}"
: "${BACKUP_KEEP:=7}"

# Nama folder diawali tanggal, jadi urutan nama sama dengan urutan waktu.
list() { find "$DIR" -mindepth 1 -maxdepth 1 -type d -name '20*' | sort; }

# fresh JAM: ada backup lengkap yang umurnya kurang dari JAM
fresh() {
  [ -n "$(find "$DIR" -mindepth 2 -maxdepth 2 -path "$DIR/20*" -name SHA256SUMS -mmin "-$(($1 * 60))")" ]
}

run_backup() {
  name=$(date +%Y%m%d-%H%M%S)
  tmp="$DIR/.partial-$name"
  rm -rf "$DIR"/.partial-*
  mkdir "$tmp"

  pg_dump -Fc -f "$tmp/database.dump"
  # File config berisi kunci enkripsi, jadi sengaja tidak ikut. Kuncinya ada di .env.
  tar -czf "$tmp/n8n-files.tar.gz" -C /n8n --exclude=./config --exclude=./crash.journal* .

  # Pastikan kedua file bisa dibaca sebelum dianggap jadi.
  pg_restore --list "$tmp/database.dump" >/dev/null
  tar -tzf "$tmp/n8n-files.tar.gz" >/dev/null
  (cd "$tmp" && sha256sum database.dump n8n-files.tar.gz > SHA256SUMS)

  # Ganti nama paling akhir, supaya folder 20* selalu berisi backup yang lengkap.
  mv "$tmp" "$DIR/$name"
  echo "Backup selesai: $name"

  # BACKUP_KEEP=0 berarti tidak menghapus apa pun.
  if [ "$BACKUP_KEEP" -gt 0 ]; then
    list | head -n "-$BACKUP_KEEP" | while IFS= read -r old; do
      rm -rf "$old"
      echo "Backup lama dihapus: ${old##*/}"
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
        # Dijalankan sebagai proses terpisah supaya satu kegagalan tidak menghentikan jadwal.
        "$0" once || echo "Backup GAGAL, dicoba lagi satu jam lagi" >&2
      fi
      sleep 3600 &
      wait $!
    done
    ;;
  *) echo "Pemakaian: backup.sh [once|check]" >&2; exit 2 ;;
esac
