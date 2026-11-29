#!/usr/bin/env bash
# Menyiapkan secret dan .env lokal (aman dijalankan berulang).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p secrets
[ -f secrets/db_password.txt ] || openssl rand -base64 24 > secrets/db_password.txt
if [ ! -f .env ]; then
  cp .env.example .env
  # hex agar aman dipakai di dalam URL Redis
  sed -i "s/^REDIS_PASSWORD=.*/REDIS_PASSWORD=$(openssl rand -hex 16)/" .env
fi
echo "OK: secrets/db_password.txt dan .env siap."
