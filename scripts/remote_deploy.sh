#!/bin/sh
# Safe operator-triggered live deployment of os-unifi onto OPNsense with automatic rollback.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
HOST="${1:-root@10.0.0.1}"
PKG_VERSION=$(python3 "${REPO_ROOT}/scripts/resolve_and_extract.py" print-version --distinfo "${REPO_ROOT}/distinfo.json")
PKG_FILE="${REPO_ROOT}/dist/os-unifi-cwmoriarty-${PKG_VERSION}.pkg"

if [ ! -f "${PKG_FILE}" ]; then
    echo "Error: ${PKG_FILE} not found. Run 'make package-remote' first." >&2
    exit 1
fi

echo "==> Uploading ${PKG_FILE} to ${HOST}:/var/tmp/os-unifi-cwmoriarty-${PKG_VERSION}.pkg..."
scp -q "${PKG_FILE}" "${HOST}:/var/tmp/os-unifi-cwmoriarty-${PKG_VERSION}.pkg"

echo "==> Backing up rollback packages & controller data, then installing os-unifi-cwmoriarty-${PKG_VERSION}..."
ssh -o BatchMode=yes "${HOST}" /bin/sh -s "${PKG_VERSION}" <<'REMOTE_SH'
set -eu
PKG_VERSION="$1"
BACKUP_DIR="/var/backups/os-unifi-rollback-$(date +%Y%m%d-%H%M%S)"
NEW_PKG="/var/tmp/os-unifi-cwmoriarty-${PKG_VERSION}.pkg"

mkdir -p "${BACKUP_DIR}"
echo "Saving rollback snapshot in ${BACKUP_DIR}..."

for oldpkg in unifi9 unifi10 unifi11 os-unifi-maxit os-unifi9-maxit os-unifi os-unifi-cwmoriarty; do
    if pkg info -e "${oldpkg}" 2>/dev/null; then
        pkg create -f tzst -o "${BACKUP_DIR}" "${oldpkg}" || true
    fi
done

service unifi stop >/dev/null 2>&1 || /usr/local/etc/rc.d/unifi onestop >/dev/null 2>&1 || true
# Stop any orphaned mongod (ppid 1) left by a previous controller, then wait for it to exit.
pkill -TERM -f 'mongod --dbpath /usr/local/share/java/unifi/data/db' >/dev/null 2>&1 || true
i=0
while [ $i -lt 60 ] && pgrep -f 'mongod --dbpath /usr/local/share/java/unifi/data/db' >/dev/null 2>&1; do
    sleep 1
    i=$((i + 1))
done

if [ -d /usr/local/share/java/unifi/data ]; then
    tar -C /usr/local/share/java/unifi -cf - data | zstd -q -o "${BACKUP_DIR}/unifi-data.tar.zst"
fi

rollback() {
    echo "ERROR: New UniFi service failed health check; rolling back from ${BACKUP_DIR}..." >&2
    /usr/local/etc/rc.d/unifi onestop >/dev/null 2>&1 || true
    pkg delete -fy os-unifi-cwmoriarty os-unifi >/dev/null 2>&1 || true
    if [ -f "${BACKUP_DIR}/unifi-data.tar.zst" ]; then
        rm -rf /usr/local/share/java/unifi/data
        mkdir -p /usr/local/share/java/unifi
        zstd -dc "${BACKUP_DIR}/unifi-data.tar.zst" | tar -C /usr/local/share/java/unifi -xf -
        chown -R unifi:unifi /usr/local/share/java/unifi/data
    fi
    for rpkg in "${BACKUP_DIR}"/*.pkg; do
        [ -f "${rpkg}" ] && pkg add "${rpkg}" || true
    done
    service unifi start || true
    exit 1
}

for conflict_pkg in os-unifi-maxit os-unifi9-maxit os-unifi unifi11 unifi10 unifi9; do
    if pkg info -e "${conflict_pkg}" 2>/dev/null; then
        pkg delete -fy "${conflict_pkg}"
    fi
done

pkg add -f "${NEW_PKG}"
rm -f "${NEW_PKG}"

sysrc -f /etc/rc.conf.d/unifi unifi_enable="YES" >/dev/null 2>&1 || true
/usr/local/etc/rc.d/unifi start

i=0
UP=0
while [ $i -lt 150 ]; do
    ST=$(/usr/local/bin/curl -sk -m 2 https://127.0.0.1:8443/status 2>/dev/null || true)
    case "${ST}" in
        *'"up":true'*)
            UP=1
            echo "Live status OK: ${ST}"
            break
            ;;
    esac
    sleep 3
    i=$((i + 3))
done

if [ "${UP}" -ne 1 ]; then
    rollback
fi

echo "Deployment complete. Rollback archive retained at ${BACKUP_DIR}"
REMOTE_SH
