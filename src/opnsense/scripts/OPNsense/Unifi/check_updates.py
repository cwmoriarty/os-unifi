#!/usr/local/bin/python3
"""Check Ubiquiti's official firmware feed for newer UniFi Network releases."""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Optional

from controller_info import detect_version

FEED_URL = (
    "https://fw-update.ubnt.com/api/firmware-latest"
    "?filter=eq~~product~~unifi"
    "&filter=eq~~channel~~release"
    "&sort=-version"
    "&limit=10"
)
VERSION_RE = re.compile(r"(\d+)\.(\d+)\.(\d+)")


def parse_version(raw: Optional[str]) -> Optional[tuple[int, int, int]]:
    if not raw:
        return None
    m = VERSION_RE.search(raw)
    if not m:
        return None
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


def pick_latest_release(entries: list[dict[str, Any]]) -> Optional[dict[str, Any]]:
    """Select the newest uos-deb13-amd64 (or highest semver) release entry."""
    candidates: list[tuple[tuple[int, int, int], int, dict[str, Any]]] = []
    for item in entries:
        ver_str = str(item.get("version", ""))
        parsed = parse_version(ver_str)
        if not parsed:
            continue
        platform = str(item.get("platform", ""))
        priority = 2 if platform == "uos-deb13-amd64" else (1 if "amd64" in platform else 0)
        candidates.append((parsed, priority, item))
    if not candidates:
        return None
    candidates.sort(key=lambda row: (row[0], row[1]), reverse=True)
    return candidates[0][2]


def check_updates(
    installed_version: Optional[str],
    feed_url: str = FEED_URL,
    timeout: int = 8,
) -> dict[str, Any]:
    req = urllib.request.Request(
        feed_url,
        headers={"Accept": "application/json", "User-Agent": "os-unifi/1.0"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            payload = json.loads(resp.read().decode("utf-8", errors="ignore"))
    except (urllib.error.URLError, TimeoutError, ValueError, OSError) as exc:
        return {
            "status": "error",
            "installed_version": installed_version,
            "latest_version": None,
            "update_available": False,
            "error": str(exc),
            "release_url": "https://community.ui.com/releases",
        }

    entries = (payload.get("_embedded") or {}).get("firmware") or []
    best = pick_latest_release(entries)
    if not best:
        return {
            "status": "error",
            "installed_version": installed_version,
            "latest_version": None,
            "update_available": False,
            "error": "No UniFi Network releases found in Ubiquiti feed.",
            "release_url": "https://community.ui.com/releases",
        }

    latest_parsed = parse_version(str(best.get("version", "")))
    latest_version = ".".join(str(x) for x in latest_parsed) if latest_parsed else str(best.get("version", ""))
    installed_parsed = parse_version(installed_version)
    update_available = bool(
        latest_parsed and installed_parsed and latest_parsed > installed_parsed
    )

    return {
        "status": "ok",
        "installed_version": installed_version,
        "latest_version": latest_version,
        "update_available": update_available,
        "channel": str(best.get("channel", "release")),
        "platform": str(best.get("platform", "")),
        "updated_at": str(best.get("updated", "")),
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
