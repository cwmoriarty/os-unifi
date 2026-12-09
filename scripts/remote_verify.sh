#!/bin/sh
# Non-disruptive cloned-DB sandbox test of UniFi Network 11+ on OPNsense host.
# Runs on isolated loopback ports (18080/18443/27118/13478) without touching live unifi10.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
HOST="${1:-root@10.0.0.1}"
UNIFI_BUILD="${REPO_ROOT}/build/unifi"
EXPECTED_VER=$(python3 "${REPO_ROOT}/scripts/resolve_and_extract.py" print-version --distinfo "${REPO_ROOT}/distinfo.json")

if [ ! -f "${UNIFI_BUILD}/lib/ace.jar" ]; then
    echo "Error: ${UNIFI_BUILD}/lib/ace.jar missing. Run 'make extract' first." >&2
    exit 1
fi

echo "==> Syncing extracted UniFi ${EXPECTED_VER} runtime to ${HOST}:/var/tmp/unifi11-verify..."
ssh -o BatchMode=yes "${HOST}" '/bin/sh -c "rm -rf /var/tmp/unifi11-verify && mkdir -p /var/tmp/unifi11-verify/app"'
COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -C "${UNIFI_BUILD}" -cf - . | \
    ssh -o BatchMode=yes "${HOST}" '/bin/sh -c "tar -C /var/tmp/unifi11-verify/app --no-xattrs -xf -"'

echo "==> Running isolated cloned-DB boot, migration, status, and local auth check on ${HOST}..."
ssh -o BatchMode=yes "${HOST}" /bin/sh -s "${EXPECTED_VER}" <<'REMOTE_SH'
set -eu
EXPECTED_VER="$1"
VERIFY_ROOT="/var/tmp/unifi11-verify"
APP_DIR="${VERIFY_ROOT}/app"
PID_FILE="${VERIFY_ROOT}/unifi-verify.pid"

LIVE_PID_BEFORE=""
if [ -f /var/run/unifi/unifi.pid ]; then
    LIVE_PID_BEFORE=$(cat /var/run/unifi/unifi.pid 2>/dev/null || true)
fi

cleanup() {
    echo "==> Cleaning up sandbox in ${VERIFY_ROOT}..."
    if [ -f "${PID_FILE}" ]; then
        VPID=$(cat "${PID_FILE}" 2>/dev/null || true)
        if [ -n "${VPID}" ] && kill -0 "${VPID}" 2>/dev/null; then
            VCHILDREN=$(pgrep -P "${VPID}" 2>/dev/null || true)
            kill -TERM "${VPID}" 2>/dev/null || true
            i=0
            while [ $i -lt 30 ] && kill -0 "${VPID}" 2>/dev/null; do
                sleep 1
                i=$((i + 1))
            done
            for cp in ${VCHILDREN}; do
                if kill -0 "${cp}" 2>/dev/null; then
                    kill -TERM "${cp}" 2>/dev/null || true
                fi
            done
            sleep 2
        fi
    fi
    # Ensure no stray sandbox mongod on port 27118 remains
    pkill -TERM -f "${VERIFY_ROOT}" 2>/dev/null || true
    sleep 1
    rm -rf "${VERIFY_ROOT}"
}
trap cleanup EXIT INT TERM

mkdir -p "${APP_DIR}/bin" "${APP_DIR}/data" "${APP_DIR}/logs" "${APP_DIR}/run" "${APP_DIR}/work"
ln -sf /usr/local/bin/mongod "${APP_DIR}/bin/mongod"

# Clone live controller data snapshot (excluding transient lock/socket files) if present
if [ -d /usr/local/share/java/unifi/data ]; then
    echo "Cloning snapshot of /usr/local/share/java/unifi/data..."
    tar -C /usr/local/share/java/unifi/data \
        --exclude='db/mongod.lock' \
        --exclude='db/WiredTiger.lock' \
        --exclude='*.sock' \
        -cf - . | tar -C "${APP_DIR}/data" -xf -
fi

# Override sandbox system.properties to bind alternate ports and loopback inform IP
python3 - "${APP_DIR}/data/system.properties" <<'PY'
import pathlib, re, sys

p = pathlib.Path(sys.argv[1])
lines = p.read_text(encoding="utf-8", errors="replace").splitlines() if p.is_file() else []
overrides = {
    "unifi.http.port": "18080",
    "unifi.https.port": "18443",
    "unifi.db.port": "27118",
    "unifi.stun.port": "13478",
    "portal.http.port": "18880",
    "portal.https.port": "18843",
    "unifi.throughput.port": "16789",
    "system_ip": "127.0.0.1",
}
out = []
for line in lines:
    s = line.strip()
    if not s or s.startswith(("#", "!")):
        out.append(line)
        continue
    key = s.split("=", 1)[0].strip()
    if key in overrides:
        out.append(f"{key}={overrides.pop(key)}")
    else:
        out.append(line)
for k, v in overrides.items():
    out.append(f"{k}={v}")
p.write_text("\n".join(out) + "\n", encoding="utf-8")
PY

chown -R unifi:unifi "${VERIFY_ROOT}"

echo "Booting UniFi ${EXPECTED_VER} sandbox on 127.0.0.1:18443 (MongoDB :27118)..."
cd "${APP_DIR}"
/usr/sbin/daemon -f -p "${PID_FILE}" -u unifi \
    /usr/local/openjdk25/bin/java \
    -Dfile.encoding=UTF-8 \
    -Djava.awt.headless=true \
    -Djava.net.preferIPv4Stack=false \
    -Dapple.awt.UIElement=true \
    -Dunifi.core.enabled=false \
    -Dunifi.mongodb.service.enabled=false \
    -Dunifi.rmq.enabled=false \
    -Dunifi.active.db.mode=mongo \
    -Dunifi.http.port=18080 \
    -Dunifi.https.port=18443 \
    -Dunifi.db.port=27118 \
    -Dunifi.stun.port=13478 \
    -Dorg.xerial.snappy.lib.path=/usr/local/lib \
    -Dorg.xerial.snappy.lib.name=libsnappyjava.so \
    -Xmx1024M \
    -XX:+UseParallelGC \
    --add-opens java.base/java.lang=ALL-UNNAMED \
    --add-opens java.base/java.time=ALL-UNNAMED \
    --add-opens java.base/sun.security.util=ALL-UNNAMED \
    --add-opens java.base/java.io=ALL-UNNAMED \
    --add-opens java.rmi/sun.rmi.transport=ALL-UNNAMED \
    -jar "${APP_DIR}/lib/ace.jar" \
    start

STATUS_JSON=""
UP_OK=0
elapsed=0
while [ $elapsed -lt 150 ]; do
    VPID=$(cat "${PID_FILE}" 2>/dev/null || true)
    if [ -z "${VPID}" ] || ! kill -0 "${VPID}" 2>/dev/null; then
        echo "ERROR: Sandbox JVM exited prematurely!" >&2
        tail -n 80 "${APP_DIR}/logs/server.log" 2>/dev/null || true
        exit 1
    fi
    STATUS_JSON=$(/usr/local/bin/curl -sk -m 2 https://127.0.0.1:18443/status 2>/dev/null || true)
    case "${STATUS_JSON}" in
        *'"up":true'*)
            UP_OK=1
            break
            ;;
    esac
    sleep 3
    elapsed=$((elapsed + 3))
done

if [ "${UP_OK}" -ne 1 ]; then
    echo "ERROR: Timed out waiting for sandbox https://127.0.0.1:18443/status" >&2
    echo "Last /status output: ${STATUS_JSON}" >&2
    tail -n 80 "${APP_DIR}/logs/server.log" 2>/dev/null || true
    exit 1
fi

echo "1) /status response: ${STATUS_JSON}"
case "${STATUS_JSON}" in
    *"\"server_version\":\"${EXPECTED_VER}\""*) ;;
    *)
        echo "ERROR: Expected server_version ${EXPECTED_VER} in /status" >&2
        exit 1
        ;;
esac

MANAGE_HEADERS=$(/usr/local/bin/curl -skI -m 5 https://127.0.0.1:18443/ 2>/dev/null | head -n 10)
echo "2) WebGUI root headers:"
echo "${MANAGE_HEADERS}"

LOGIN_RESP=$(/usr/local/bin/curl -sk -m 5 -w "\nHTTP_CODE:%{http_code}" \
    -H "Content-Type: application/json" \
    -X POST -d '{"username":"__probe__","password":"__probe__"}' \
    https://127.0.0.1:18443/api/login 2>/dev/null)
echo "3) Standalone /api/login probe:"
echo "${LOGIN_RESP}"
case "${LOGIN_RESP}" in
    *'api.err.Invalid'*|*'Invalid'*|*'HTTP_CODE:400'*|*'HTTP_CODE:401'*)
        echo "   -> Confirmed standalone local authentication endpoint active (no unifi-core SSO redirect)"
        ;;
    *)
        echo "ERROR: Unexpected /api/login response!" >&2
        exit 1
        ;;
esac

if [ -n "${LIVE_PID_BEFORE}" ]; then
    LIVE_PID_AFTER=$(cat /var/run/unifi/unifi.pid 2>/dev/null || true)
    LIVE_STATUS=$(/usr/local/bin/curl -sk -m 2 https://127.0.0.1:8443/status 2>/dev/null || true)
    echo "4) Live controller check (PID ${LIVE_PID_BEFORE} -> ${LIVE_PID_AFTER}): ${LIVE_STATUS}"
    if [ "${LIVE_PID_BEFORE}" != "${LIVE_PID_AFTER}" ]; then
        echo "ERROR: Live unifi PID changed!" >&2
        exit 1
    fi
fi

echo "==> ALL SANDBOX VERIFICATION CHECKS PASSED FOR UNIFI ${EXPECTED_VER}"
REMOTE_SH
