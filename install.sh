#!/bin/sh
# One-command on-firewall installer and upgrader for os-unifi-cwmoriarty on OPNsense.
# Works on stock OPNsense 24/25/26/27 (amd64 & arm64), includes automatic data/ backup,
# fast uncompressed local pkg assembly, health verification, and automatic rollback.
#
# Usage (directly on OPNsense as root):
#   fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh
#   fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh -s -- --upgrade
#   OS_UNIFI_REF=v11.1.61 fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/v11.1.61/install.sh | sh
set -eu

REF="${OS_UNIFI_REF:-main}"
REPO_URL="${OS_UNIFI_REPO_URL:-https://github.com/cwmoriarty/os-unifi/archive/${REF}.tar.gz}"
WORK_DIR="${OS_UNIFI_WORK_DIR:-/var/tmp/os-unifi-install}"
CACHE_DIR="${OS_UNIFI_CACHE_DIR:-/var/cache/os-unifi}"
NO_REPO="${OS_UNIFI_NO_REPO:-0}"
UPGRADE=0
LOCAL_SRC=""

while [ $# -gt 0 ]; do
    case "$1" in
        --upgrade) UPGRADE=1; shift ;;
        --src) LOCAL_SRC="$2"; shift 2 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    echo "Error: install.sh must be run as root on OPNsense." >&2
    exit 1
fi

HOST_ARCH=$(uname -m 2>/dev/null || echo "amd64")
case "${HOST_ARCH}" in
    x86_64|amd64) ARCH="amd64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) echo "Error: Unsupported architecture: ${HOST_ARCH}" >&2; exit 1 ;;
esac

# Check if any package in a list is installed
has_any_pkg() {
    for p in "$@"; do
        if pkg info -e "${p}" 2>/dev/null; then
            return 0
        fi
    done
    return 1
}

# Install the first available package from a preference list
install_first_available() {
    for p in "$@"; do
        if pkg info -e "${p}" 2>/dev/null; then
            return 0
        fi
    done
    for p in "$@"; do
        if pkg rquery '%n' "${p}" >/dev/null 2>&1; then
            pkg install -y "${p}"
            return 0
        fi
    done
    return 1
}

# Wait up to 90s for any concurrent OPNsense pkg process to release /var/db/pkg/local.sqlite
wait_for_pkg_lock() {
    _w=0
    while [ ${_w} -lt 45 ]; do
        if ! fstat /var/db/pkg/local.sqlite 2>/dev/null | grep -q 'pkg'; then
            return 0
        fi
        if [ ${_w} -eq 0 ]; then
            echo "==> Waiting for another pkg process to finish..."
        fi
        sleep 2
        _w=$((_w + 1))
    done
    return 0
}

echo "==> Checking FreeBSD runtime dependencies (${ARCH})..."
NEED_COMMUNITY_REPO=0
if ! has_any_pkg openjdk25 openjdk21 openjdk17; then
    pkg rquery '%n' openjdk25 >/dev/null 2>&1 || pkg rquery '%n' openjdk21 >/dev/null 2>&1 || NEED_COMMUNITY_REPO=1
fi
if ! has_any_pkg mongodb70 mongodb80 mongodb60; then
    pkg rquery '%n' mongodb70 >/dev/null 2>&1 || pkg rquery '%n' mongodb80 >/dev/null 2>&1 || NEED_COMMUNITY_REPO=1
fi
if ! has_any_pkg snappyjava; then
    pkg rquery '%n' snappyjava >/dev/null 2>&1 || NEED_COMMUNITY_REPO=1
fi

if [ "${NEED_COMMUNITY_REPO}" -eq 1 ]; then
    if [ "${NO_REPO}" = "1" ]; then
        echo "Error: openjdk25, mongodb70, or snappyjava are not in your enabled pkg repos." >&2
        echo "Enable the OPNsense community repo (mimugmail) or install them manually, then re-run." >&2
        exit 1
    fi
    if [ ! -f /usr/local/etc/pkg/repos/mimugmail.conf ]; then
        echo "==> Adding OPNsense community repo (mimugmail, priority 5 < OPNsense 11) for OpenJDK/MongoDB/Snappy..."
        mkdir -p /usr/local/etc/pkg/repos
        cat > /usr/local/etc/pkg/repos/mimugmail.conf <<'REPO'
mimugmail: {
  url: "https://opn-repo.routerperformance.net/repo/${ABI}",
  priority: 5,
  enabled: yes
}
REPO
        pkg update -q -r mimugmail || pkg update -q
    fi
fi

install_first_available openjdk25 openjdk21 openjdk17 || {
    echo "Error: Could not install OpenJDK (openjdk25/21/17). Check pkg repositories." >&2
    exit 1
}
install_first_available mongodb70 mongodb80 mongodb60 || {
    echo "Error: Could not install MongoDB (mongodb70/80/60). Check pkg repositories." >&2
    exit 1
}
install_first_available snappyjava || {
    echo "Error: Could not install snappyjava. Check pkg repositories." >&2
    exit 1
}

# Match the system's active Python for optional pymongo (DB compaction)
if [ -x /usr/local/bin/python3 ]; then
    PY_VER=$(/usr/local/bin/python3 -c 'import sys; print(f"{sys.version_info.major}{sys.version_info.minor}")' 2>/dev/null || echo "")
    if [ -n "${PY_VER}" ] && ! pkg info -e "py${PY_VER}-pymongo" 2>/dev/null; then
        pkg install -y "py${PY_VER}-pymongo" >/dev/null 2>&1 || true
    fi
fi

mkdir -p "${WORK_DIR}" "${CACHE_DIR}"

if [ -n "${LOCAL_SRC}" ] && [ -f "${LOCAL_SRC}/scripts/resolve_and_extract.py" ]; then
    SRC_DIR="${LOCAL_SRC}"
else
    echo "==> Fetching os-unifi-cwmoriarty source (${REF})..."
    rm -rf "${WORK_DIR}/src"
    mkdir -p "${WORK_DIR}/src"
    fetch -q -o - "${REPO_URL}" | tar -C "${WORK_DIR}/src" --strip-components=1 -xzf -
    SRC_DIR="${WORK_DIR}/src"
fi

# Refresh distinfo.json on --upgrade or non-amd64 architecture
DISTINFO_ARCH=$(/usr/local/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("arch","amd64"))' "${SRC_DIR}/distinfo.json" 2>/dev/null || echo "amd64")
if [ "${UPGRADE}" -eq 1 ] || [ "${ARCH}" != "${DISTINFO_ARCH}" ]; then
    echo "==> Resolving latest UniFi Network release (${ARCH}) from Ubiquiti..."
    /usr/local/bin/python3 "${SRC_DIR}/scripts/resolve_and_extract.py" update-distinfo \
        --distinfo "${SRC_DIR}/distinfo.json" \
        --arch "${ARCH}"
fi

PKG_VERSION=$(/usr/local/bin/python3 "${SRC_DIR}/scripts/resolve_and_extract.py" print-version --distinfo "${SRC_DIR}/distinfo.json")
echo "==> Extracting UniFi Network ${PKG_VERSION}..."
rm -rf "${WORK_DIR}/build" "${WORK_DIR}/stage" "${WORK_DIR}/dist"
mkdir -p "${WORK_DIR}/build" "${WORK_DIR}/dist"

/usr/local/bin/python3 "${SRC_DIR}/scripts/resolve_and_extract.py" extract \
    --distinfo "${SRC_DIR}/distinfo.json" \
    --cache-dir "${CACHE_DIR}" \
    --out-dir "${WORK_DIR}/build"

echo "==> Staging and assembling local package os-unifi-cwmoriarty-${PKG_VERSION} (uncompressed tar, <1s)..."
/bin/sh "${SRC_DIR}/scripts/stage_tree.sh" \
    --repo-root "${SRC_DIR}" \
    --unifi-build "${WORK_DIR}/build" \
    --stage-dir "${WORK_DIR}/stage" \
    --version "${PKG_VERSION}"

# Use uncompressed tar for the transient on-device package (avoids re-compressing 275 MB of JARs!)
pkg create -f tar \
    -m "${WORK_DIR}/stage" \
    -r "${WORK_DIR}/stage" \
    -p "${WORK_DIR}/stage/plist" \
    -o "${WORK_DIR}/dist"

NEW_PKG="${WORK_DIR}/dist/os-unifi-cwmoriarty-${PKG_VERSION}.pkg"

BACKUP_DIR="/var/backups/os-unifi-rollback-$(date +%Y%m%d-%H%M%S)"
mkdir -p "${BACKUP_DIR}"
echo "==> Saving rollback snapshot in ${BACKUP_DIR}..."
for oldpkg in unifi9 unifi10 unifi11 os-unifi-maxit os-unifi9-maxit os-unifi os-unifi-cwmoriarty; do
    if pkg info -e "${oldpkg}" 2>/dev/null; then
        pkg create -f tar -o "${BACKUP_DIR}" "${oldpkg}" >/dev/null 2>&1 || true
    fi
done

wait_for_pkg_lock

echo "==> Stopping existing UniFi service (if running)..."
service unifi onestop >/dev/null 2>&1 || true
pkill -TERM -f 'mongod --dbpath /usr/local/share/java/unifi/data/db' >/dev/null 2>&1 || true
i=0
while [ $i -lt 30 ] && pgrep -f 'mongod --dbpath /usr/local/share/java/unifi/data/db' >/dev/null 2>&1; do
    sleep 1
    i=$((i + 1))
done

if [ -d /usr/local/share/java/unifi/data ]; then
    if command -v zstd >/dev/null 2>&1; then
        tar -C /usr/local/share/java/unifi -cf - data | zstd -q -T0 -o "${BACKUP_DIR}/unifi-data.tar.zst"
    else
        tar -C /usr/local/share/java/unifi -czf "${BACKUP_DIR}/unifi-data.tar.gz" data
    fi
fi

rollback() {
    echo "ERROR: UniFi ${PKG_VERSION} failed health check; rolling back from ${BACKUP_DIR}..." >&2
    service unifi onestop >/dev/null 2>&1 || true
    pkg delete -fy os-unifi-cwmoriarty >/dev/null 2>&1 || true
    if [ -f "${BACKUP_DIR}/unifi-data.tar.zst" ]; then
        rm -rf /usr/local/share/java/unifi/data
        mkdir -p /usr/local/share/java/unifi
        zstd -dc "${BACKUP_DIR}/unifi-data.tar.zst" | tar -C /usr/local/share/java/unifi -xf -
        chown -R unifi:unifi /usr/local/share/java/unifi/data
    elif [ -f "${BACKUP_DIR}/unifi-data.tar.gz" ]; then
        rm -rf /usr/local/share/java/unifi/data
        mkdir -p /usr/local/share/java/unifi
        tar -C /usr/local/share/java/unifi -xzf "${BACKUP_DIR}/unifi-data.tar.gz"
        chown -R unifi:unifi /usr/local/share/java/unifi/data
    fi
    for rpkg in "${BACKUP_DIR}"/*.pkg; do
        [ -f "${rpkg}" ] && pkg add -f "${rpkg}" >/dev/null 2>&1 || true
    done
    service unifi onestart >/dev/null 2>&1 || true
    exit 1
}

for oldpkg in os-unifi-maxit os-unifi9-maxit os-unifi unifi11 unifi10 unifi9; do
    if pkg info -e "${oldpkg}" 2>/dev/null; then
        pkg delete -fy "${oldpkg}" || rollback
    fi
done

echo "==> Installing os-unifi-cwmoriarty-${PKG_VERSION}..."
pkg add -f "${NEW_PKG}" || rollback

chown -R unifi:unifi /usr/local/share/java/unifi/data /usr/local/share/java/unifi/logs /usr/local/share/java/unifi/run /usr/local/share/java/unifi/work 2>/dev/null || true

# Reload OPNsense template & cron if config.xml already configures unifi; otherwise enable by default
mkdir -p /etc/rc.conf.d
if [ -f /conf/config.xml ] && grep -q '<unifi>' /conf/config.xml 2>/dev/null; then
    configctl template reload OPNsense/Unifi >/dev/null 2>&1 || true
    configctl cron restart >/dev/null 2>&1 || true
fi
if [ ! -f /etc/rc.conf.d/unifi ]; then
    printf 'unifi_enable="YES"\n' > /etc/rc.conf.d/unifi
fi

service unifi onerestart || rollback
service unifi onestatus || rollback

GUI_PORT=8443
if [ -f /usr/local/share/java/unifi/data/system.properties ]; then
    _p=$(sed -n 's/^unifi\.https\.port=\([0-9][0-9]*\).*/\1/p' /usr/local/share/java/unifi/data/system.properties | head -n 1)
    [ -n "${_p}" ] && GUI_PORT="${_p}"
fi

echo "==> Verifying UniFi ${PKG_VERSION} on https://127.0.0.1:${GUI_PORT}/status..."
READY=0
for _t in $(seq 1 45); do
    if command -v curl >/dev/null 2>&1; then
        if curl -sk --connect-timeout 2 "https://127.0.0.1:${GUI_PORT}/status" 2>/dev/null | grep -q '"server_version"'; then
            READY=1
            break
        fi
    elif service unifi onestatus >/dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 2
done

if [ "${READY}" -ne 1 ]; then
    rollback
fi

# Clean up staging dir and keep only the 3 most recent rollback snapshots
rm -rf "${WORK_DIR}/build" "${WORK_DIR}/stage" "${WORK_DIR}/dist"
ls -1dt /var/backups/os-unifi-rollback-* 2>/dev/null | tail -n +4 | xargs -r rm -rf 2>/dev/null || true

echo "==> os-unifi-cwmoriarty ${PKG_VERSION} installed and verified."
echo "    UniFi Controller: https://$(hostname):${GUI_PORT}/"
echo "    OPNsense WebGUI:  Services -> Unifi (/ui/unifi/general/index)"
