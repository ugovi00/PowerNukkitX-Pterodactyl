#!/usr/bin/env bash
set -Eeuo pipefail

cd /home/container

# PowerNukkitX GitHub repository
REPO="${PNX_REPOSITORY:-PowerNukkitX/PowerNukkitX}"
API="https://api.github.com/repos/${REPO}/releases/latest"

# Server configuration
JAR_FILE="${SERVER_JARFILE:-powernukkitx.jar}"
VERSION_FILE=".powernukkitx-release"

echo "[PNX] Checking latest stable GitHub Release..."

# Temporary files
json_tmp="$(mktemp)"
jar_tmp="$(mktemp --suffix=.jar)"

cleanup() {
    rm -f "$json_tmp" "$jar_tmp"
}
trap cleanup EXIT

# Download latest stable release information
curl -fsSL \
    -H "Accept: application/vnd.github+json" \
    "$API" \
    -o "$json_tmp"

tag="$(jq -er '.tag_name' "$json_tmp")"

# Find PowerNukkitX JAR
url="$(jq -r '
    [.assets[]
    | select(.name | ascii_downcase == "powernukkitx.jar")
    | .browser_download_url][0] // empty
' "$json_tmp")"

if [[ -z "$url" ]]; then
    url="$(jq -r '
        [.assets[]
        | select(.name | ascii_downcase | endswith(".jar"))
        | select(.name | ascii_downcase | contains("powernukkitx"))
        | .browser_download_url][0] // empty
    ' "$json_tmp")"
fi

if [[ -z "$url" ]]; then
    url="$(jq -r '
        [.assets[]
        | select(.name | ascii_downcase | endswith(".jar"))]
        | if length == 1 then .[0].browser_download_url else empty end
    ' "$json_tmp")"
fi

if [[ -z "$url" || "$url" == "null" ]]; then
    echo "[PNX] ERROR: Cannot identify a unique PowerNukkitX JAR."
    jq -r '.assets[].name' "$json_tmp"
    exit 1
fi

# Check installed version
old=""
if [[ -f "$VERSION_FILE" ]]; then
    old="$(cat "$VERSION_FILE")"
fi

# Download update only if necessary
if [[ "$old" != "$tag" || ! -s "$JAR_FILE" ]]; then
    echo "[PNX] Updating ${old:-none} -> ${tag}"

    curl -fL --retry 3 --retry-delay 2 "$url" -o "$jar_tmp"

    # Validate downloaded JAR
    jar tf "$jar_tmp" >/dev/null

    # Backup previous version
    if [[ -f "$JAR_FILE" ]]; then
        cp -f "$JAR_FILE" "${JAR_FILE}.previous"
    fi

    install -m 0644 "$jar_tmp" "$JAR_FILE"

    printf '%s\n' "$tag" > "${VERSION_FILE}.tmp"
    mv -f "${VERSION_FILE}.tmp" "$VERSION_FILE"
else
    echo "[PNX] Version ${tag} is already installed."
fi

# Java memory: fixed maximum of 1 GB
MEMORY=1024

# JVM flags
JAVA_FLAGS="${JAVA_FLAGS:--XX:+UseG1GC -XX:+ParallelRefProcEnabled -XX:MaxGCPauseMillis=200}"

echo "[PNX] Starting PowerNukkitX ${tag}"
echo "[PNX] Maximum Java memory: ${MEMORY} MB"

# Start server
# Intentional word splitting for JVM arguments.
# shellcheck disable=SC2086
exec java ${JAVA_FLAGS} -Xms128M "-Xmx${MEMORY}M" -jar "$JAR_FILE"
