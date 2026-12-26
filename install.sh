#!/bin/sh
# One-command on-firewall installer and upgrader for os-unifi-cwmoriarty on OPNsense.
# Usage (directly on OPNsense as root):
#   fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh
#   fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh -s -- --upgrade
set -eu

REPO_URL="${OS_UNIFI_REPO_URL:-https://github.com/cwmoriarty/os-unifi/archive/refs/heads/main.tar.gz}"
WORK_DIR="${OS_UNIFI_WORK_DIR:-/var/tmp/os-unifi-install}"
CACHE_DIR="${OS_UNIFI_CACHE_DIR:-/var/cache/os-unifi}"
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

echo "==> Ensuring FreeBSD runtime dependencies are installed..."
for dep in openjdk25 mongodb70 snappyjava python313 py313-pymongo; do
    if ! pkg info -e "${dep}" 2>/dev/null; then
        pkg install -y "${dep}"
    fi
done

mkdir -p "${WORK_DIR}" "${CACHE_DIR}"

if [ -n "${LOCAL_SRC}" ] && [ -f "${LOCAL_SRC}/scripts/resolve_and_extract.py" ]; then
    SRC_DIR="${LOCAL_SRC}"
else
    echo "==> Fetching os-unifi-cwmoriarty source..."
    rm -rf "${WORK_DIR}/src"
    mkdir -p "${WORK_DIR}/src"
    fetch -q -o - "${REPO_URL}" | tar -C "${WORK_DIR}/src" --strip-components=1 -xzf -
    SRC_DIR="${WORK_DIR}/src"
fi

if [ "${UPGRADE}" -eq 1 ]; then
    echo "==> Resolving latest UniFi Network release from Ubiquiti..."
    /usr/local/bin/python3 "${SRC_DIR}/scripts/resolve_and_extract.py" update-distinfo \
        --distinfo "${SRC_DIR}/distinfo.json"
fi

PKG_VERSION=$(/usr/local/bin/python3 "${SRC_DIR}/scripts/resolve_and_extract.py" print-version --distinfo "${SRC_DIR}/distinfo.json")
echo "==> Extracting UniFi Network ${PKG_VERSION}..."
rm -rf "${WORK_DIR}/build" "${WORK_DIR}/stage" "${WORK_DIR}/dist"
mkdir -p "${WORK_DIR}/build" "${WORK_DIR}/dist"

/usr/local/bin/python3 "${SRC_DIR}/scripts/resolve_and_extract.py" extract \
    --distinfo "${SRC_DIR}/distinfo.json" \
    --cache-dir "${CACHE_DIR}" \
    --out-dir "${WORK_DIR}/build"

echo "==> Staging and building os-unifi-cwmoriarty-${PKG_VERSION}.pkg..."
/bin/sh "${SRC_DIR}/scripts/stage_tree.sh" \
    --repo-root "${SRC_DIR}" \
    --unifi-build "${WORK_DIR}/build" \
    --stage-dir "${WORK_DIR}/stage" \
    --version "${PKG_VERSION}"

pkg create -f tzst \
    -m "${WORK_DIR}/stage" \
    -r "${WORK_DIR}/stage" \
    -p "${WORK_DIR}/stage/plist" \
    -o "${WORK_DIR}/dist"

NEW_PKG="${WORK_DIR}/dist/os-unifi-cwmoriarty-${PKG_VERSION}.pkg"

echo "==> Stopping existing UniFi service (if running)..."
service unifi onestop >/dev/null 2>&1 || true
pkill -TERM -f 'mongod --dbpath /usr/local/share/java/unifi/data/db' >/dev/null 2>&1 || true
i=0
while [ $i -lt 30 ] && pgrep -f 'mongod --dbpath /usr/local/share/java/unifi/data/db' >/dev/null 2>&1; do
    sleep 1
    i=$((i + 1))
done

for oldpkg in os-unifi-maxit os-unifi9-maxit os-unifi unifi11 unifi10 unifi9; do
    if pkg info -e "${oldpkg}" 2>/dev/null; then
        pkg delete -fy "${oldpkg}"
    fi
done

echo "==> Installing ${NEW_PKG}..."
pkg add -f "${NEW_PKG}"

chown -R unifi:unifi /usr/local/share/java/unifi/data /usr/local/share/java/unifi/logs /usr/local/share/java/unifi/run /usr/local/share/java/unifi/work 2>/dev/null || true
rm -f /usr/local/share/java/unifi/work/unifi-appcds.jsa

mkdir -p /etc/rc.conf.d
if [ ! -f /etc/rc.conf.d/unifi ]; then
    printf 'unifi_enable="YES"\n' > /etc/rc.conf.d/unifi
fi

service unifi restart
service unifi status

rm -rf "${WORK_DIR}/build" "${WORK_DIR}/stage" "${WORK_DIR}/dist"
echo "==> os-unifi-cwmoriarty ${PKG_VERSION} installed and running."
