#!/usr/local/bin/python3
"""Return JSON status and recent log tail for an async WebGUI upgrade."""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

STATUS_FILE = Path("/var/run/unifi-upgrade.status")
PID_FILE = Path("/var/run/unifi-upgrade.pid")
LOG_FILE = Path("/var/log/unifi-upgrade.log")


def main() -> int:
    state = "idle"
    if STATUS_FILE.is_file():
        state = STATUS_FILE.read_text(encoding="utf-8", errors="ignore").strip() or "idle"

    if state == "running" and PID_FILE.is_file():
        try:
            pid = int(PID_FILE.read_text(encoding="utf-8").strip())
            os.kill(pid, 0)
        except Exception:
            state = "failed"

    log_tail = ""
    if LOG_FILE.is_file():
        lines = LOG_FILE.read_text(encoding="utf-8", errors="ignore").splitlines()
        log_tail = "\n".join(lines[-20:])

    json.dump({"state": state, "log": log_tail}, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
