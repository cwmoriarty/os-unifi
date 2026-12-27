#!/bin/sh
# Self-contained async in-place UniFi Network upgrade launcher.
# Never executes remote shell scripts from GitHub: fetches ONLY Ubiquiti's official
# SHA256-verified .deb via locally installed scripts in /usr/local/share/os-unifi-cwmoriarty.
set -eu

BUNDLE_DIR="/usr/local/share/os-unifi-cwmoriarty"
LOG_FILE="/var/log/unifi-upgrade.log"
STATUS_FILE="/var/run/unifi-upgrade.status"
PID_FILE="/var/run/unifi-upgrade.pid"

if [ -f "${PID_FILE}" ]; then
    OLD_PID=$(cat "${PID_FILE}" 2>/dev/null || true)
    if [ -n "${OLD_PID}" ] && kill -0 "${OLD_PID}" 2>/dev/null; then
        echo "running"
        exit 0
    fi
fi

if [ ! -f "${BUNDLE_DIR}/scripts/resolve_and_extract.py" ] || [ ! -f "${BUNDLE_DIR}/scripts/stage_tree.sh" ]; then
    printf 'failed\n' > "${STATUS_FILE}"
    echo "Error: Local upgrade bundle missing in ${BUNDLE_DIR}. Reinstall os-unifi-cwmoriarty." > "${LOG_FILE}"
    echo "failed"
    exit 1
fi

printf 'running\n' > "${STATUS_FILE}"
: > "${LOG_FILE}"

/usr/sbin/daemon -f -o "${LOG_FILE}" -p "${PID_FILE}" /bin/sh -c '
set -eu
BUNDLE_DIR="/usr/local/share/os-unifi-cwmoriarty"
WORK_DIR="/var/tmp/os-unifi-upgrade"
CACHE_DIR="/var/cache/os-unifi"
STATUS_FILE="/var/run/unifi-upgrade.status"
PID_FILE="/var/run/unifi-upgrade.pid"

finish_fail() {
    printf "failed\n" > "${STATUS_FILE}"
    rm -f "${PID_FILE}"
    exit 1
}

HOST_ARCH=$(uname -m 2>/dev/null || echo "amd64")
case "${HOST_ARCH}" in
    x86_64|amd64) ARCH="amd64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) echo "Unsupported architecture: ${HOST_ARCH}"; finish_fail ;;
esac

rm -rf "${WORK_DIR}"
mkdir -p "${WORK_DIR}/src" "${WORK_DIR}/build" "${WORK_DIR}/dist" "${CACHE_DIR}"
cp -R "${BUNDLE_DIR}/"* "${WORK_DIR}/src/"

echo "==> Resolving latest Ubiquiti UniFi Network release (${ARCH})..."
/usr/local/bin/python3 "${WORK_DIR}/src/scripts/resolve_and_extract.py" update-distinfo \
    --distinfo "${WORK_DIR}/src/distinfo.json" --arch "${ARCH}" || finish_fail

PKG_VERSION=$(/usr/local/bin/python3 "${WORK_DIR}/src/scripts/resolve_and_extract.py" print-version \
    --distinfo "${WORK_DIR}/src/distinfo.json")

echo "==> Downloading and verifying UniFi ${PKG_VERSION} from Ubiquiti..."
/usr/local/bin/python3 "${WORK_DIR}/src/scripts/resolve_and_extract.py" extract \
    --distinfo "${WORK_DIR}/src/distinfo.json" \
    --cache-dir "${CACHE_DIR}" \
    --out-dir "${WORK_DIR}/build" || finish_fail

echo "==> Packaging os-unifi-cwmoriarty-${PKG_VERSION} locally..."
/bin/sh "${WORK_DIR}/src/scripts/stage_tree.sh" \
    --repo-root "${WORK_DIR}/src" \
    --unifi-build "${WORK_DIR}/build" \
    --stage-dir "${WORK_DIR}/stage" \
    --version "${PKG_VERSION}" || finish_fail

pkg create -f tar \
    -m "${WORK_DIR}/stage" \
    -r "${WORK_DIR}/stage" \
    -p "${WORK_DIR}/stage/plist" \
    -o "${WORK_DIR}/dist" || finish_fail

NEW_PKG="${WORK_DIR}/dist/os-unifi-cwmoriarty-${PKG_VERSION}.pkg"
BACKUP_DIR="/var/backups/os-unifi-rollback-$(date +%Y%m%d-%H%M%S)"
mkdir -p "${BACKUP_DIR}"
echo "==> Saving rollback backup in ${BACKUP_DIR}..."
for oldpkg in os-unifi-cwmoriarty os-unifi; do
    if pkg info -e "${oldpkg}" 2>/dev/null; then
        pkg create -f tar -o "${BACKUP_DIR}" "${oldpkg}" >/dev/null 2>&1 || true
    fi
done

echo "==> Checking pkg database lock..."
_w=0
while [ ${_w} -lt 45 ] && fstat /var/db/pkg/local.sqlite 2>/dev/null | grep -q "pkg"; do
    sleep 2
    _w=$((_w + 1))
done

echo "==> Stopping UniFi controller cleanly..."
service unifi onestop >/dev/null 2>&1 || true
pkill -TERM -f "mongod --dbpath /usr/local/share/java/unifi/data/db" >/dev/null 2>&1 || true
i=0
while [ $i -lt 30 ] && pgrep -f "mongod --dbpath /usr/local/share/java/unifi/data/db" >/dev/null 2>&1; do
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
    echo "ERROR: Upgrade failed health check; restoring backup from ${BACKUP_DIR}..."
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
    finish_fail
}

echo "==> Installing os-unifi-cwmoriarty-${PKG_VERSION}..."
pkg add -f "${NEW_PKG}" || rollback
chown -R unifi:unifi /usr/local/share/java/unifi/data /usr/local/share/java/unifi/logs /usr/local/share/java/unifi/run /usr/local/share/java/unifi/work 2>/dev/null || true

service unifi onerestart || rollback

GUI_PORT=8443
if [ -f /usr/local/share/java/unifi/data/system.properties ]; then
    _p=$(sed -n "s/^unifi\.https\.port=\([0-9][0-9]*\).*/\1/p" /usr/local/share/java/unifi/data/system.properties | head -n 1)
    [ -n "${_p}" ] && GUI_PORT="${_p}"
fi

echo "==> Verifying UniFi ${PKG_VERSION} on https://127.0.0.1:${GUI_PORT}/status..."
READY=0
for _t in $(seq 1 45); do
    if command -v curl >/dev/null 2>&1 && curl -sk --connect-timeout 2 "https://127.0.0.1:${GUI_PORT}/status" 2>/dev/null | grep -q "\"server_version\""; then
        READY=1
        break
    fi
    sleep 2
done

[ "${READY}" -eq 1 ] || rollback

rm -rf "${WORK_DIR}"
ls -1dt /var/backups/os-unifi-rollback-* 2>/dev/null | tail -n +4 | xargs -r rm -rf 2>/dev/null || true
echo "==> Upgrade to UniFi ${PKG_VERSION} complete."
printf "done\n" > "${STATUS_FILE}"
rm -f "${PID_FILE}"
'

echo "started"
