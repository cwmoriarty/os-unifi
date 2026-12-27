#!/bin/sh
# Assemble stage/ directory, +MANIFEST, plist, and lifecycle scripts for os-unifi-cwmoriarty.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UNIFI_BUILD=""
STAGE_DIR=""
PKG_VERSION=""

while [ $# -gt 0 ]; do
    case "$1" in
        --repo-root) REPO_ROOT="$2"; shift 2 ;;
        --unifi-build) UNIFI_BUILD="$2"; shift 2 ;;
        --stage-dir) STAGE_DIR="$2"; shift 2 ;;
        --version) PKG_VERSION="$2"; shift 2 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

[ -n "${UNIFI_BUILD}" ] || UNIFI_BUILD="${REPO_ROOT}/build/unifi"
[ -n "${STAGE_DIR}" ] || STAGE_DIR="${REPO_ROOT}/stage"
case "${REPO_ROOT}" in /*) ;; *) REPO_ROOT="$(pwd)/${REPO_ROOT}" ;; esac
case "${UNIFI_BUILD}" in /*) ;; *) UNIFI_BUILD="$(pwd)/${UNIFI_BUILD}" ;; esac
case "${STAGE_DIR}" in /*) ;; *) STAGE_DIR="$(pwd)/${STAGE_DIR}" ;; esac
if [ -z "${PKG_VERSION}" ]; then
    PKG_VERSION=$(python3 "${REPO_ROOT}/scripts/resolve_and_extract.py" print-version --distinfo "${REPO_ROOT}/distinfo.json")
fi

if [ ! -f "${UNIFI_BUILD}/lib/ace.jar" ]; then
    echo "Error: ${UNIFI_BUILD}/lib/ace.jar not found (run 'make extract' first)" >&2
    exit 1
fi

rm -rf "${STAGE_DIR}"
mkdir -p \
    "${STAGE_DIR}/usr/local/share/java/unifi/bin" \
    "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/rc.d" \
    "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/scripts" \
    "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/src" \
    "${STAGE_DIR}/usr/local/etc/rc.d" \
    "${STAGE_DIR}/usr/local/etc/inc/plugins.inc.d" \
    "${STAGE_DIR}/usr/local/opnsense/version"

# Copy extracted UniFi runtime (excluding any runtime data/logs/run/work directories)
(
    cd "${UNIFI_BUILD}"
    for item in *; do
        case "${item}" in
            data|logs|run|work) continue ;;
        esac
        cp -R "${item}" "${STAGE_DIR}/usr/local/share/java/unifi/"
    done
)

# Symlink FreeBSD native mongod into UniFi bin/
rm -f "${STAGE_DIR}/usr/local/share/java/unifi/bin/mongod"
ln -s /usr/local/bin/mongod "${STAGE_DIR}/usr/local/share/java/unifi/bin/mongod"

# Install standalone login page for UniFi 11+ (Ubiquiti removed AngularJS login UI from uos-deb13,
# causing /manage/account/login -> swai.js -> /v2/api/info 401 -> infinite window.location.reload loop).
if [ -f "${REPO_ROOT}/src/unifi-login/login.html" ]; then
    mkdir -p "${STAGE_DIR}/usr/local/share/java/unifi/webapps/ROOT/app-unifi"
    cp "${REPO_ROOT}/src/unifi-login/login.html" \
        "${STAGE_DIR}/usr/local/share/java/unifi/webapps/ROOT/app-unifi/login.html"
    chmod 0644 "${STAGE_DIR}/usr/local/share/java/unifi/webapps/ROOT/app-unifi/login.html"
    URLREWRITE="${STAGE_DIR}/usr/local/share/java/unifi/webapps/ROOT/WEB-INF/urlrewrite.xml"
    if [ -f "${URLREWRITE}" ]; then
        python3 - "${URLREWRITE}" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
if "/app-unifi/login.html" not in txt:
    login_rule = (
        "    <rule>\n"
        "        <from>^/manage/account/login.*$</from>\n"
        "        <set type=\"response-header\" name=\"X-Frame-Options\">SAMEORIGIN</set>\n"
        "        <to last=\"true\">/app-unifi/login.html</to>\n"
        "    </rule>\n"
    )
    anchor = "    <rule>\n        <from>^/manage/.*$</from>"
    if anchor in txt:
        txt = txt.replace(anchor, login_rule + anchor, 1)
    else:
        txt = txt.replace("</urlrewrite>", login_rule + "</urlrewrite>", 1)
    p.write_text(txt, encoding="utf-8")
PY
    fi
fi

# Stage FreeBSD rc.d script and OPNsense MVC / configd / plugin hook files
cp "${REPO_ROOT}/rc.d/unifi" "${STAGE_DIR}/usr/local/etc/rc.d/unifi"
chmod 0755 "${STAGE_DIR}/usr/local/etc/rc.d/unifi"

cp -R "${REPO_ROOT}/src/etc/"* "${STAGE_DIR}/usr/local/etc/"
cp -R "${REPO_ROOT}/src/opnsense/"* "${STAGE_DIR}/usr/local/opnsense/"
chmod 0755 "${STAGE_DIR}/usr/local/opnsense/scripts/OPNsense/Unifi/"*

# Bundle self-contained local build tools (<100 KB) so WebGUI upgrades never curl|sh from GitHub
cp "${REPO_ROOT}/distinfo.json" "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/distinfo.json"
cp "${REPO_ROOT}/pkg-descr" "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/pkg-descr"
cp "${REPO_ROOT}/rc.d/unifi" "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/rc.d/unifi"
cp "${REPO_ROOT}/scripts/resolve_and_extract.py" "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/scripts/resolve_and_extract.py"
cp "${REPO_ROOT}/scripts/stage_tree.sh" "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/scripts/stage_tree.sh"
cp -R "${REPO_ROOT}/src/"* "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/src/"
chmod 0755 \
    "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/rc.d/unifi" \
    "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/scripts/resolve_and_extract.py" \
    "${STAGE_DIR}/usr/local/share/os-unifi-cwmoriarty/scripts/stage_tree.sh"

# Remove any accidental __pycache__ or .DS_Store files from stage
find "${STAGE_DIR}/usr" \( -name "__pycache__" -o -name "*.pyc" -o -name ".DS_Store" \) -exec rm -rf {} +

# Detect OPNsense product_abi and architecture dynamically (lowercase schema matching OPNsense firmware UI)
OPNSENSE_ABI="26.7"
if command -v opnsense-version >/dev/null 2>&1; then
    _detected_abi=$(opnsense-version -a 2>/dev/null || true)
    [ -n "${_detected_abi}" ] && OPNSENSE_ABI="${_detected_abi}"
fi
HOST_ARCH=$(uname -m 2>/dev/null || echo "amd64")
case "${HOST_ARCH}" in
    x86_64|amd64) HOST_ARCH="amd64" ;;
    aarch64|arm64) HOST_ARCH="arm64" ;;
esac

# OPNsense firmware plugin metadata descriptor
cat > "${STAGE_DIR}/usr/local/opnsense/version/unifi" <<EOF
{
    "product_abi": "${OPNSENSE_ABI}",
    "product_arch": "${HOST_ARCH}",
    "product_email": "cwm@cwmoriarty.com",
    "product_id": "os-unifi-cwmoriarty",
    "product_name": "unifi",
    "product_tier": "3",
    "product_version": "${PKG_VERSION}",
    "product_website": "https://github.com/cwmoriarty/os-unifi"
}
EOF

# Generate plist covering all files and symlinks under /usr/local (never data/)
(
    cd "${STAGE_DIR}"
    find usr \( -type f -o -type l \) | sort | sed 's|^|/|' > "${STAGE_DIR}/plist"
)

cat > "${STAGE_DIR}/+POST_INSTALL" <<'EOF'
#!/bin/sh
if ! pw groupshow unifi >/dev/null 2>&1; then
    pw groupadd unifi -g 975 >/dev/null 2>&1 || pw groupadd unifi >/dev/null 2>&1 || true
fi
if ! pw usershow unifi >/dev/null 2>&1; then
    pw useradd unifi -u 975 -g unifi -d /nonexistent -s /usr/sbin/nologin -c "UniFi Wireless Controller" >/dev/null 2>&1 || \
        pw useradd unifi -g unifi -d /nonexistent -s /usr/sbin/nologin -c "UniFi Wireless Controller" >/dev/null 2>&1 || true
fi

for dir in data logs run work; do
    if [ ! -d "/usr/local/share/java/unifi/${dir}" ]; then
        install -d -o unifi -g unifi -m 0750 "/usr/local/share/java/unifi/${dir}"
    fi
done
if [ ! -d /var/run/unifi ]; then
    install -d -o unifi -g unifi -m 0755 /var/run/unifi
fi

rm -f /tmp/opnsense_menu_cache.xml /tmp/opnsense_acl_cache.json \
    /usr/local/share/java/unifi/work/unifi.aot \
    /usr/local/share/java/unifi/work/unifi.aot.flags \
    /usr/local/share/java/unifi/work/unifi-appcds.jsa
rm -rf /tmp/volt/* /var/cache/opnsense/volt/* 2>/dev/null || true

if [ -x /usr/sbin/service ]; then
    /usr/sbin/service configd restart >/dev/null 2>&1 || true
fi
if [ -x /usr/local/etc/rc.configure_plugins ]; then
    /usr/local/etc/rc.configure_plugins >/dev/null 2>&1 || true
fi
exit 0
EOF
chmod 0755 "${STAGE_DIR}/+POST_INSTALL"

cat > "${STAGE_DIR}/+PRE_DEINSTALL" <<'EOF'
#!/bin/sh
if [ -x /usr/local/etc/rc.d/unifi ]; then
    /usr/local/etc/rc.d/unifi onestop >/dev/null 2>&1 || true
fi
rm -f /tmp/opnsense_menu_cache.xml /tmp/opnsense_acl_cache.json \
    /usr/local/share/java/unifi/work/unifi.aot \
    /usr/local/share/java/unifi/work/unifi.aot.flags \
    /usr/local/share/java/unifi/work/unifi-appcds.jsa
rm -rf /tmp/volt/* /var/cache/opnsense/volt/* 2>/dev/null || true
echo "os-unifi-cwmoriarty: controller data preserved at /usr/local/share/java/unifi/data"
exit 0
EOF
chmod 0755 "${STAGE_DIR}/+PRE_DEINSTALL"

cat > "${STAGE_DIR}/+POST_DEINSTALL" <<'EOF'
#!/bin/sh
if [ -x /usr/sbin/service ]; then
    /usr/sbin/service configd restart >/dev/null 2>&1 || true
fi
if [ -x /usr/local/sbin/configctl ]; then
    /usr/local/sbin/configctl cron restart >/dev/null 2>&1 || true
fi
exit 0
EOF
chmod 0755 "${STAGE_DIR}/+POST_DEINSTALL"

# Generate valid JSON +MANIFEST using Python so scripts and descriptions are properly escaped
python3 - "${REPO_ROOT}" "${STAGE_DIR}" "${PKG_VERSION}" <<'PY'
import json
import os
import pathlib
import subprocess
import sys

repo_root = pathlib.Path(sys.argv[1])
stage_dir = pathlib.Path(sys.argv[2])
pkg_version = sys.argv[3]

flatsize = 0
for root, _, files in os.walk(stage_dir / "usr"):
    for fn in files:
        p = pathlib.Path(root) / fn
        if not p.is_symlink():
            flatsize += p.stat().st_size

default_deps = {
    "openjdk25": {"origin": "java/openjdk25", "version": "25.0.5.1+2.f.1_2"},
    "mongodb70": {"origin": "databases/mongodb70", "version": "7.0.48"},
    "snappyjava": {"origin": "archivers/snappy-java", "version": "1.1.10.8_2"},
    "python313": {"origin": "lang/python313", "version": "3.13.18_1"},
    "py313-pymongo": {"origin": "databases/py-pymongo", "version": "4.18.2_1"},
}

def query_pkg(name: str) -> tuple[str, str] | None:
    res = subprocess.run(
        ["/usr/local/sbin/pkg", "query", "%o|%v", name],
        capture_output=True,
        text=True,
    )
    if res.returncode == 0 and "|" in res.stdout.strip():
        origin, ver = res.stdout.strip().splitlines()[0].split("|", 1)
        return origin, ver
    return None

deps = dict(default_deps)
abi = "FreeBSD:15:*"
arch = "freebsd:15:*"

if pathlib.Path("/usr/local/sbin/pkg").is_file():
    # Dynamically resolve installed runtime packages (works across OPNsense 24/25/26/27)
    detected_deps: dict[str, dict[str, str]] = {}

    for jdk in ("openjdk25", "openjdk21", "openjdk17"):
        q = query_pkg(jdk)
        if q:
            detected_deps[jdk] = {"origin": q[0], "version": q[1]}
            break

    for mongo in ("mongodb70", "mongodb80", "mongodb60"):
        q = query_pkg(mongo)
        if q:
            detected_deps[mongo] = {"origin": q[0], "version": q[1]}
            break

    q_snappy = query_pkg("snappyjava")
    if q_snappy:
        detected_deps["snappyjava"] = {"origin": q_snappy[0], "version": q_snappy[1]}

    # Active Python package (e.g. python313 on OPNsense 26.7/27.1, python311 on OPNsense 24/25/26.1)
    active_py = f"python{sys.version_info.major}{sys.version_info.minor}"
    py_candidates = [active_py] + [c for c in ("python313", "python312", "python311") if c != active_py]
    for cand in py_candidates:
        q = query_pkg(cand)
        if q:
            detected_deps[cand] = {"origin": q[0], "version": q[1]}
            py_ver = cand.replace("python", "")
            q_pymongo = query_pkg(f"py{py_ver}-pymongo")
            if q_pymongo:
                detected_deps[f"py{py_ver}-pymongo"] = {
                    "origin": q_pymongo[0],
                    "version": q_pymongo[1],
                }
            break

    if detected_deps:
        deps = detected_deps

    res = subprocess.run(
        ["/usr/local/sbin/pkg", "config", "ABI"],
        capture_output=True,
        text=True,
    )
    if res.returncode == 0 and res.stdout.strip():
        parts = res.stdout.strip().split(":")
        if len(parts) >= 2:
            abi = f"{parts[0]}:{parts[1]}:*"
            arch = f"{parts[0].lower()}:{parts[1]}:*"

desc = (repo_root / "pkg-descr").read_text(encoding="utf-8").strip()
post_install = (stage_dir / "+POST_INSTALL").read_text(encoding="utf-8")
pre_deinstall = (stage_dir / "+PRE_DEINSTALL").read_text(encoding="utf-8")
post_deinstall = (stage_dir / "+POST_DEINSTALL").read_text(encoding="utf-8")

manifest = {
    "name": "os-unifi-cwmoriarty",
    "version": pkg_version,
    "origin": "opnsense/os-unifi-cwmoriarty",
    "comment": "UniFi Network 11+ Controller Service and Weekly Scheduler",
    "desc": desc,
    "maintainer": "cwm@cwmoriarty.com",
    "www": "https://github.com/cwmoriarty/os-unifi",
    "abi": abi,
    "arch": arch,
    "prefix": "/usr/local",
    "flatsize": flatsize,
    "licenselogic": "single",
    "licenses": ["BSD2CLAUSE"],
    "deps": deps,
    "scripts": {
        "post-install": post_install,
        "pre-deinstall": pre_deinstall,
        "post-deinstall": post_deinstall,
    },
}

(stage_dir / "+MANIFEST").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
PY

echo "Staged os-unifi-cwmoriarty-${PKG_VERSION} in ${STAGE_DIR}"
