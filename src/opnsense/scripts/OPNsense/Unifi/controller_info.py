#!/usr/local/bin/python3
"""Report UniFi controller running/starting state, uptime, memory, and installed version as JSON."""

from __future__ import annotations

import json
import os
import re
import ssl
import subprocess
import sys
import urllib.request
from pathlib import Path
from typing import Any, Optional

VERSION_RE = re.compile(r"(\d+\.\d+\.\d+)")


def format_uptime(seconds: Optional[int]) -> Optional[str]:
    """Format elapsed seconds into a short, readable duration."""
    if seconds is None or seconds < 0:
        return None
    if seconds < 60:
        return "less than a minute"
    minutes = seconds // 60
    if minutes < 60:
        return f"{minutes} minute" if minutes == 1 else f"{minutes} minutes"
    hours = minutes // 60
    rem_minutes = minutes % 60
    if hours < 24:
        h_str = f"{hours} hour" if hours == 1 else f"{hours} hours"
        if rem_minutes == 0:
            return h_str
        m_str = f"{rem_minutes} minute" if rem_minutes == 1 else f"{rem_minutes} minutes"
        return f"{h_str}, {m_str}"
    days = hours // 24
    rem_hours = hours % 24
    d_str = f"{days} day" if days == 1 else f"{days} days"
    if rem_hours == 0:
        return d_str
    h_str = f"{rem_hours} hour" if rem_hours == 1 else f"{rem_hours} hours"
    return f"{d_str}, {h_str}"


def read_gui_port(basedir: Path) -> int:
    props = basedir / "data" / "system.properties"
    if props.is_file():
        try:
            for line in props.read_text(encoding="utf-8", errors="ignore").splitlines():
                line = line.strip()
                if line.startswith("unifi.https.port="):
                    val = int(line.split("=", 1)[1].strip())
                    if 1 <= val <= 65535:
                        return val
        except (OSError, ValueError):
            pass
    return 8443


def probe_http_status(port: int) -> tuple[bool, Optional[str]]:
    """Probe local https://127.0.0.1:<port>/status and return (is_ready, server_version)."""
    try:
        ctx = ssl._create_unverified_context()
        req = urllib.request.Request(f"https://127.0.0.1:{port}/status")
        with urllib.request.urlopen(req, timeout=2, context=ctx) as resp:
            payload = json.loads(resp.read().decode("utf-8", errors="ignore"))
            meta = payload.get("meta") or {}
            is_up = bool(meta.get("up") is True)
            raw = str(meta.get("server_version", ""))
            m = VERSION_RE.search(raw)
            return is_up, (m.group(1) if m else None)
    except Exception:
        return False, None


def detect_version(
    basedir: Path,
    skip_pkg: bool = False,
    skip_http: bool = False,
    http_version: Optional[str] = None,
) -> Optional[str]:
    """Detect installed UniFi Network Application version."""
    for rel in ("webapps/ROOT/app-unifi/manifest.json", "webapps/ROOT/app-unifi/package.json"):
        candidate = basedir / rel
        if candidate.is_file():
            try:
                data = json.loads(candidate.read_text(encoding="utf-8", errors="ignore"))
                raw = str(data.get("version", ""))
                m = VERSION_RE.search(raw)
                if m:
                    return m.group(1)
            except (OSError, ValueError, TypeError):
                pass

    if http_version:
        return http_version

    if not skip_http:
        _, ver = probe_http_status(read_gui_port(basedir))
        if ver:
            return ver

    if not skip_pkg and os.access("/usr/local/sbin/pkg", os.X_OK):
        for args in (
            ["/usr/local/sbin/pkg", "query", "%v", "os-unifi-cwmoriarty"],
            ["/usr/local/sbin/pkg", "query", "%v", "os-unifi"],
            ["/usr/local/sbin/pkg", "query", "%v", "-g", "unifi[0-9]*"],
        ):
            try:
                out = subprocess.check_output(args, stderr=subprocess.DEVNULL, text=True, timeout=3)
                first = out.strip().splitlines()[0] if out.strip() else ""
                m = VERSION_RE.search(first)
                if m:
                    return m.group(1)
            except Exception:
                pass

    return None


def _read_rss_kb(pid: int) -> int:
    try:
        out = subprocess.check_output(
            ["/bin/ps", "-o", "rss=", "-p", str(pid)],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=2,
        ).strip()
        return int(out) if out.isdigit() else 0
    except Exception:
        return 0


def detect_process(pidfile: Path, basedir: Optional[Path] = None) -> tuple[bool, Optional[int], Optional[int], Optional[int]]:
    """Return (running, pid, uptime_seconds, memory_mb) for UniFi (+ mongod if running)."""
    pid: Optional[int] = None
    if pidfile.is_file():
        try:
            pid = int(pidfile.read_text(encoding="utf-8").strip())
        except (OSError, ValueError):
            pid = None

    if pid is not None:
        try:
            os.kill(pid, 0)
        except OSError:
            pid = None

    if pid is None:
        return False, None, None, None

    uptime_seconds: Optional[int] = None
    try:
        out = subprocess.check_output(
            ["/bin/ps", "-o", "etimes=", "-p", str(pid)],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=2,
        ).strip()
        if out.isdigit():
            uptime_seconds = int(out)
    except Exception:
        uptime_seconds = None

    rss_kb = _read_rss_kb(pid)
    if basedir is not None:
        mongo_pidfile = basedir / "run" / "mongod.pid"
        if mongo_pidfile.is_file():
            try:
                mpid = int(mongo_pidfile.read_text(encoding="utf-8").strip())
                if mpid != pid:
                    rss_kb += _read_rss_kb(mpid)
            except Exception:
                pass
    memory_mb = round(rss_kb / 1024) if rss_kb > 0 else None

    return True, pid, uptime_seconds, memory_mb


def collect_info(
    basedir: Path,
    pidfile: Path,
    skip_pkg: bool = False,
    skip_http: bool = False,
) -> dict[str, Any]:
    gui_port = read_gui_port(basedir)
    running, pid, uptime_seconds, memory_mb = detect_process(pidfile, basedir=basedir)

    ready = False
    http_ver: Optional[str] = None
    if running and not skip_http:
        ready, http_ver = probe_http_status(gui_port)

    version = detect_version(
        basedir,
        skip_pkg=skip_pkg,
        skip_http=skip_http or (running and http_ver is not None),
        http_version=http_ver,
    )
    uptime_human = format_uptime(uptime_seconds) if running else None

    if not running:
        state = "stopped"
    elif skip_http or ready:
        state = "running"
    else:
        state = "starting"

    if version:
        release_url = f"https://community.ui.com/releases?search=UniFi+Network+Application+{version}"
    else:
        release_url = "https://community.ui.com/releases"

    return {
        "status": state,
        "running": running,
        "ready": ready if running else False,
        "pid": pid,
        "version": version,
        "uptime_seconds": uptime_seconds,
        "uptime_human": uptime_human,
        "memory_mb": memory_mb,
        "gui_port": gui_port,
        "release_url": release_url,
    }


def main() -> int:
    basedir = Path(os.environ.get("UNIFI_BASEDIR", "/usr/local/share/java/unifi"))
    pidfile = Path(os.environ.get("UNIFI_PIDFILE", "/var/run/unifi/unifi.pid"))
    skip_pkg = os.environ.get("UNIFI_SKIP_PKG", "0") == "1"
    skip_http = os.environ.get("UNIFI_SKIP_HTTP", "0") == "1"
    info = collect_info(basedir, pidfile, skip_pkg=skip_pkg, skip_http=skip_http)
    json.dump(info, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
