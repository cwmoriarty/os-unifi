#!/bin/sh
# Async in-place upgrade launcher for os-unifi-cwmoriarty from the OPNsense WebGUI.
set -eu

REPO_INSTALLER="https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh"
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

if ! command -v fetch >/dev/null 2>&1; then
    printf 'failed\n' > "${STATUS_FILE}"
    echo "Error: fetch utility not found." > "${LOG_FILE}"
    echo "failed"
    exit 1
fi

printf 'running\n' > "${STATUS_FILE}"
: > "${LOG_FILE}"

/usr/sbin/daemon -f -p "${PID_FILE}" /bin/sh -c "
    if fetch -q -o - '${REPO_INSTALLER}' | /bin/sh -s -- --upgrade >>'${LOG_FILE}' 2>&1; then
        printf 'done\n' > '${STATUS_FILE}'
    else
        printf 'failed\n' > '${STATUS_FILE}'
    fi
    rm -f '${PID_FILE}'
"

echo "started"
