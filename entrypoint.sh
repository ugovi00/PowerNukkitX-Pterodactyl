#!/usr/bin/env bash
set -Eeuo pipefail
cd /home/container
if [[ -z "${STARTUP:-}" ]]; then
  echo "[Pterodactyl] ERROR: STARTUP is empty."
  exit 1
fi
echo "[Pterodactyl] Executing: ${STARTUP}"
exec /bin/bash -lc "${STARTUP}"
