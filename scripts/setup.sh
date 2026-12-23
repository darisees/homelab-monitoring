#!/usr/bin/env bash
# Menyiapkan .env dan sertifikat HTTPS lokal. Aman dijalankan ulang:
# nilai yang sudah ada tidak diganti, hanya variabel baru dari .env.example yang ditambahkan.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077

[ -f .env ] || { : > .env; echo ".env dibuat"; }

while IFS= read -r line; do
  name=${line%%=*}
  case $line in
    "" | \#*) continue ;;
    *=CHANGE_ME) line=$name=$(openssl rand -hex 32) ;;
  esac
  grep -q "^$name=" .env && continue
  printf '%s\n' "$line" >> .env
  echo ".env: $name ditambahkan"
done < .env.example

if [ -f nginx/certs/homelab.crt ] && [ -f nginx/certs/homelab.key ]; then
  echo "Sertifikat sudah ada, dilewati"
else
  mkdir -p nginx/certs
  openssl req -x509 -newkey rsa:2048 -nodes -days 397 \
    -keyout nginx/certs/homelab.key -out nginx/certs/homelab.crt \
    -subj "/CN=homelab.localhost" \
    -addext "subjectAltName=DNS:n8n.localhost,DNS:grafana.localhost,DNS:localhost" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "extendedKeyUsage=serverAuth" 2>/dev/null
  echo "Sertifikat HTTPS lokal dibuat, berlaku 397 hari"
fi
