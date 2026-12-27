#!/usr/local/bin/python3
"""Check Ubiquiti's official firmware feed for newer UniFi Network releases matching host arch."""

from __future__ import annotations

import json
import os
import platform
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Optional

from controller_info import detect_version

FEED_URLS = (
    "https://fw-update.ui.com/api/firmware-latest"
    "?filter=eq~~product~~unifi&filter=eq~~channel~~release&sort=-version&limit=20",
    "https://fw-update.ubnt.com/api/firmware-latest"
    "?filter=eq~~product~~unifi&filter=eq~~channel~~release&sort=-version&limit=20",
)
VERSION_RE = re.compile(r"(\d+)\.(\d+)\.(\d+)")


def host_arch() -> str:
    raw = platform.machine().lower()
    if raw in ("arm64", "aarch64"):
        return "arm64"
    return "amd64"


def parse_version(raw: Optional[str]) -> Optional[tuple[int, int, int]]:
    if not raw:
        return None
    m = VERSION_RE.search(raw)
    if not m:
        return None
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


def pick_latest_release(
    entries: list[dict[str, Any]],
    arch: str = "amd64",
) -> Optional[dict[str, Any]]:
    """Select the newest uos-deb13-<arch> (or -<arch>) release entry compatible with this host."""
    candidates: list[tuple[tuple[int, int, int], int, dict[str, Any]]] = []
    exact_platform = f"uos-deb13-{arch}"
    arch_suffix = f"-{arch}"

    for item in entries:
        ver_str = str(item.get("version", ""))
        parsed = parse_version(ver_str)
        if not parsed:
            continue
        plat = str(item.get("platform", ""))
        if not plat.endswith(arch_suffix):
            continue
        priority = 2 if plat == exact_platform else 1
        candidates.append((parsed, priority, item))

    if not candidates:
        return None
    candidates.sort(key=lambda row: (row[0], row[1]), reverse=True)
    return candidates[0][2]


def check_updates(
    installed_version: Optional[str],
    feed_url: Optional[str] = None,
    arch: Optional[str] = None,
    timeout: int = 8,
) -> dict[str, Any]:
    target_arch = arch or host_arch()
    urls = (feed_url,) if feed_url else FEED_URLS
    payload: Optional[dict[str, Any]] = None
    last_err = "Unable to contact Ubiquiti firmware feed."

    for url in urls:
        req = urllib.request.Request(
            url,
            headers={"Accept": "application/json", "User-Agent": "os-unifi-cwmoriarty/1.0"},
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                payload = json.loads(resp.read().decode("utf-8", errors="ignore"))
                break
        except (urllib.error.URLError, TimeoutError, ValueError, OSError) as exc:
            last_err = str(exc)

    if payload is None:
        return {
            "status": "error",
            "installed_version": installed_version,
            "latest_version": None,
            "update_available": False,
            "error": last_err,
            "release_url": "https://community.ui.com/releases",
        }

    entries = (payload.get("_embedded") or {}).get("firmware") or []
    best = pick_latest_release(entries, arch=target_arch)
    if not best:
        return {
            "status": "error",
            "installed_version": installed_version,
            "latest_version": None,
            "update_available": False,
            "error": f"No UniFi Network releases found for {target_arch} in Ubiquiti feed.",
            "release_url": "https://community.ui.com/releases",
        }

    latest_parsed = parse_version(str(best.get("version", "")))
    latest_version = ".".join(str(x) for x in latest_parsed) if latest_parsed else str(best.get("version", ""))
    installed_parsed = parse_version(installed_version)
    update_available = bool(
        latest_parsed and installed_parsed and latest_parsed > installed_parsed
    )
    size_bytes = best.get("file_size")
    size_mb = round(int(size_bytes) / (1024 * 1024), 1) if isinstance(size_bytes, int) and size_bytes > 0 else None

    return {
        "status": "ok",
        "installed_version": installed_version,
        "latest_version": latest_version,
        "update_available": update_available,
        "channel": str(best.get("channel", "release")),
        "platform": str(best.get("platform", "")),
        "updated_at": str(best.get("updated", "")),
        "sha256": str(best.get("sha256_checksum", "")),
        "size_mb": size_mb,
        "release_url": f"https://community.ui.com/releases?search=UniFi+Network+Application+{latest_version}",
    }


def main() -> int:
    basedir = Path(os.environ.get("UNIFI_BASEDIR", "/usr/local/share/java/unifi"))
    skip_pkg = os.environ.get("UNIFI_SKIP_PKG", "0") == "1"
    skip_http = os.environ.get("UNIFI_SKIP_HTTP", "0") == "1"
    installed = detect_version(basedir, skip_pkg=skip_pkg, skip_http=skip_http)
    result = check_updates(installed)
    json.dump(result, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
