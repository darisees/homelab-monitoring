#!/usr/bin/env bash
# Menyiapkan .env dan sertifikat HTTPS lokal. Aman dijalankan ulang: file yang sudah ada tidak ditimpa.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077

if [ -f .env ]; then
  echo ".env sudah ada, dilewati"
else
  tmp=$(mktemp .env.XXXXXX)
  trap 'rm -f "$tmp"' EXIT
  while IFS= read -r line; do
    case $line in
      *=CHANGE_ME) printf '%s=%s\n' "${line%%=*}" "$(openssl rand -hex 32)" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < .env.example > "$tmp"
  mv "$tmp" .env
  trap - EXIT
  echo ".env dibuat dengan rahasia acak"
fi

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
