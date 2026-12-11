#!/bin/bash
set -e
cd /mnt/server
apt-get update
apt-get install -y --no-install-recommends curl jq ca-certificates
rm -rf /var/lib/apt/lists/*
REPO="${PNX_REPOSITORY:-PowerNukkitX/PowerNukkitX}"
API="https://api.github.com/repos/${REPO}/releases/latest"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
curl -fsSL -H "Accept: application/vnd.github+json" "$API" -o "$tmp"
tag="$(jq -er '.tag_name' "$tmp")"
url="$(jq -r '[.assets[] | select(.name|ascii_downcase == "powernukkitx.jar") | .browser_download_url][0] // empty' "$tmp")"
if [ -z "$url" ]; then
  url="$(jq -r '[.assets[] | select(.name|ascii_downcase|endswith(".jar")) | select(.name|ascii_downcase|contains("powernukkitx")) | .browser_download_url][0] // empty' "$tmp")"
fi
if [ -z "$url" ]; then
  url="$(jq -r '[.assets[] | select(.name|ascii_downcase|endswith(".jar"))] | if length == 1 then .[0].browser_download_url else empty end' "$tmp")"
fi
if [ -z "$url" ] || [ "$url" = null ]; then
  echo "ERROR: Cannot identify a unique PowerNukkitX JAR asset."
  jq -r '.assets[].name' "$tmp"
  exit 1
fi
curl -fL --retry 3 "$url" -o powernukkitx.jar
printf '%s\\n' "$tag" > .powernukkitx-release

# Create the startup script in the persistent server directory.
cat > start.sh <<'STARTSCRIPT'
#!/usr/bin/env bash
set -Eeuo pipefail
cd /home/container

REPO="${PNX_REPOSITORY:-PowerNukkitX/PowerNukkitX}"
JAR_FILE="${SERVER_JARFILE:-powernukkitx.jar}"
API="https://api.github.com/repos/${REPO}/releases/latest"
VERSION_FILE=".powernukkitx-release"

echo "[PNX] Checking latest stable GitHub Release..."
json_tmp="$(mktemp)"
jar_tmp="$(mktemp --suffix=.jar)"
trap 'rm -f "$json_tmp" "$jar_tmp"' EXIT

curl -fsSL -H "Accept: application/vnd.github+json" "$API" -o "$json_tmp"
tag="$(jq -er '.tag_name' "$json_tmp")"

url="$(jq -r '[.assets[] | select(.name|ascii_downcase == "powernukkitx.jar") | .browser_download_url][0] // empty' "$json_tmp")"
if [[ -z "$url" ]]; then
  url="$(jq -r '[.assets[] | select(.name|ascii_downcase|endswith(".jar")) | select(.name|ascii_downcase|contains("powernukkitx")) | .browser_download_url][0] // empty' "$json_tmp")"
fi
if [[ -z "$url" ]]; then
  url="$(jq -r '[.assets[] | select(.name|ascii_downcase|endswith(".jar"))] | if length == 1 then .[0].browser_download_url else empty end' "$json_tmp")"
fi
if [[ -z "$url" || "$url" == "null" ]]; then
  echo "[PNX] ERROR: Could not identify an unambiguous JAR asset for ${tag}."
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
  printf '%s\\n' "$tag" > "${VERSION_FILE}.tmp"
  mv -f "${VERSION_FILE}.tmp" "$VERSION_FILE"
else
  echo "[PNX] ${tag} already installed."
fi

MEMORY="${SERVER_MEMORY:-4096}"
JAVA_FLAGS="${JAVA_FLAGS:--XX:+UseG1GC -XX:+ParallelRefProcEnabled -XX:MaxGCPauseMillis=200}"
echo "[PNX] Starting PowerNukkitX ${tag}"
# Intentional word splitting: JAVA_FLAGS contains multiple JVM options.
# shellcheck disable=SC2086
exec java ${JAVA_FLAGS} -Xms128M "-Xmx${MEMORY}M" -jar "$JAR_FILE"
STARTSCRIPT
chmod 0755 start.sh
echo "Installed PowerNukkitX ${tag}; start.sh created."
