#!/bin/sh
# Trigger an in-place upgrade of os-unifi-cwmoriarty from the OPNsense WebGUI.
set -eu

REPO_INSTALLER="https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh"
LOG_FILE="/var/log/unifi-upgrade.log"

if ! command -v fetch >/dev/null 2>&1; then
    echo "Error: fetch utility not found."
    exit 1
fi

if fetch -q -o - "${REPO_INSTALLER}" | /bin/sh -s -- --upgrade >"${LOG_FILE}" 2>&1; then
    echo "Upgrade complete. See ${LOG_FILE} for details."
else
    echo "Upgrade failed. See ${LOG_FILE} for details."
    exit 1
fi
