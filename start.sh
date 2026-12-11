#!/usr/bin/env bash
set -Eeuo pipefail
cd /home/container

REPO="${PNX_REPOSITORY:-PowerNukkitX/PowerNukkitX}"
API="https://api.github.com/repos/${REPO}/releases/latest"
JAR_FILE="${SERVER_JARFILE:-powernukkitx.jar}"
VERSION_FILE=".powernukkitx-release"
PORT="${SERVER_PORT:-19132}"
MEMORY=1024

if ! [[ "$PORT" =~ ^[1-9][0-9]{0,4}$ ]] || (( PORT > 65535 )); then
  echo "[PNX] ERROR: Invalid Pterodactyl SERVER_PORT: ${PORT}"
  exit 1
fi

for bin in curl jq python3 java; do
  command -v "$bin" >/dev/null || { echo "[PNX] ERROR: required command missing: $bin"; exit 1; }
done

echo "[PNX] Checking latest stable GitHub Release..."
json_tmp="$(mktemp)"
jar_tmp="$(mktemp --suffix=.jar)"
trap 'rm -f "$json_tmp" "$jar_tmp"' EXIT
curl -fsSL --retry 3 -H "Accept: application/vnd.github+json" "$API" -o "$json_tmp"
tag="$(jq -er '.tag_name' "$json_tmp")"
url="$(jq -r '[.assets[] | select(.name|ascii_downcase == "powernukkitx.jar") | .browser_download_url][0] // empty' "$json_tmp")"
if [[ -z "$url" ]]; then
  url="$(jq -r '[.assets[] | select(.name|ascii_downcase|endswith(".jar")) | select(.name|ascii_downcase|contains("powernukkitx")) | .browser_download_url][0] // empty' "$json_tmp")"
fi
if [[ -z "$url" ]]; then
  url="$(jq -r '[.assets[] | select(.name|ascii_downcase|endswith(".jar"))] | if length == 1 then .[0].browser_download_url else empty end' "$json_tmp")"
fi
if [[ -z "$url" || "$url" == "null" ]]; then
  echo "[PNX] ERROR: Cannot identify a unique PowerNukkitX JAR for ${tag}."
  jq -r '.assets[].name' "$json_tmp"
  exit 1
fi

old=""
[[ ! -f "$VERSION_FILE" ]] || old="$(cat "$VERSION_FILE")"
if [[ "$old" != "$tag" || ! -s "$JAR_FILE" ]]; then
  echo "[PNX] Updating ${old:-none} -> ${tag}"
  curl -fL --retry 3 --retry-delay 2 "$url" -o "$jar_tmp"
  jar tf "$jar_tmp" >/dev/null
  [[ ! -f "$JAR_FILE" ]] || cp -f "$JAR_FILE" "${JAR_FILE}.previous"
  install -m 0644 "$jar_tmp" "$JAR_FILE"
  printf '%s\n' "$tag" > "${VERSION_FILE}.tmp"
  mv -f "${VERSION_FILE}.tmp" "$VERSION_FILE"
else
  echo "[PNX] ${tag} already installed."
fi

# The installer seeds pnx.yml from the real PowerNukkitX 3.x config template.
if [[ ! -f pnx.yml ]]; then
  if [[ -f pnx.yml.default ]]; then
    cp pnx.yml.default pnx.yml
    echo '[PNX] Created pnx.yml from the bundled default configuration.'
  else
    echo '[PNX] ERROR: pnx.yml and pnx.yml.default are missing. Reinstall the server with the updated Egg.'
    exit 1
  fi
fi

# Update only settings.port at the top-level settings section; leave all other YAML intact.
python3 - "$PORT" pnx.yml <<'PYPORT'
import re, sys
port, path = sys.argv[1], sys.argv[2]
with open(path, encoding='utf-8') as f:
    lines = f.readlines()
in_settings = False
found = False
out = []
for line in lines:
    if re.match(r'^\S', line):
        in_settings = line.strip() == 'settings:'
    if in_settings and re.match(r'^  port\s*:', line):
        newline = '\n' if line.endswith('\n') else ''
        line = re.sub(r'^(  port\s*:\s*).*(?:\r?\n)?$', lambda m: m.group(1) + port + newline, line)
        found = True
    out.append(line)
if not found:
    raise SystemExit('[PNX] ERROR: Could not find settings.port under settings: in pnx.yml; file left unchanged.')
with open(path, 'w', encoding='utf-8') as f:
    f.writelines(out)
print(f'[PNX] Configured settings.port={port} (Pterodactyl allocation).')
PYPORT

JAVA_FLAGS="${JAVA_FLAGS:--XX:+UseG1GC -XX:+ParallelRefProcEnabled -XX:MaxGCPauseMillis=200}"
echo "[PNX] Starting PowerNukkitX ${tag}; Java heap max ${MEMORY} MB; Bedrock UDP port ${PORT}"
# Intentional word splitting: JAVA_FLAGS contains multiple JVM options.
# shellcheck disable=SC2086
exec java ${JAVA_FLAGS} -Xms128M "-Xmx${MEMORY}M" -jar "$JAR_FILE"
