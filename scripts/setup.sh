#!/usr/bin/env bash
# Prepares .env and a local HTTPS certificate. Safe to run again:
# existing values are kept, only new variables from .env.example are added.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077

[ -f .env ] || { : > .env; echo ".env created"; }
# Without a line break at the end, the next variable would be glued to the last value.
[ -z "$(tail -c 1 .env)" ] || echo >> .env

while IFS= read -r line; do
  name=${line%%=*}
  case $line in
    "" | \#*) continue ;;
    *=CHANGE_ME) line=$name=$(openssl rand -hex 32) ;;
  esac
  grep -q "^$name=" .env && continue
  printf '%s\n' "$line" >> .env
  echo ".env: $name added"
done < .env.example

if [ -f nginx/certs/homelab.crt ] && [ -f nginx/certs/homelab.key ]; then
  echo "Certificate already exists, skipped"
else
  mkdir -p nginx/certs
  openssl req -x509 -newkey rsa:2048 -nodes -days 397 \
    -keyout nginx/certs/homelab.key -out nginx/certs/homelab.crt \
    -subj "/CN=homelab.localhost" \
    -addext "subjectAltName=DNS:n8n.localhost,DNS:grafana.localhost,DNS:localhost" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "extendedKeyUsage=serverAuth" 2>/dev/null
  echo "Local HTTPS certificate created, valid for 397 days"
fi
