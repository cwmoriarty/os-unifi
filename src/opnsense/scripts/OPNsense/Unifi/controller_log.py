#!/usr/local/bin/python3
"""Read and filter UniFi controller log files (server.log, mongod.log, startup.log)."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from typing import Any

LOGS_DIR = Path("/usr/local/share/java/unifi/logs")
LOG_FILES = {
    "server": "server.log",
    "mongod": "mongod.log",
    "startup": "startup.log",
}
LEVEL_RANK = {
    "critical": 4,
    "error": 3,
    "warn": 2,
    "info": 1,
    "debug": 0,
}
UNIFI_LINE_RE = re.compile(r"^\[([^\]]+)\]\s+<([^>]+)>\s+([A-Z]+)\s+(\S+)\s+-\s+(.*)$")
MAX_TAIL_BYTES = 512 * 1024
MAX_DETAILS_CHARS = 3000
DEFAULT_LIMIT = 150


def _normalize_level(raw: str) -> str:
    token = raw.strip().upper()
    if token in ("FATAL", "CRIT", "CRITICAL", "EMERG", "ALERT", "F"):
        return "critical"
    if token in ("ERROR", "ERR", "E"):
        return "error"
    if token in ("WARN", "WARNING", "W"):
        return "warn"
    if token in ("INFO", "NOTICE", "I"):
        return "info"
    return "debug"


def _short_ts(raw_ts: str) -> str:
    # "2026-12-27T10:41:56,849-05:00" -> "12-27 10:41:56"
    m = re.match(r"^\d{4}-(\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2})", raw_ts.strip())
    return f"{m.group(1)} {m.group(2)}" if m else raw_ts[:19]


def _read_tail_text(path: Path, max_bytes: int = MAX_TAIL_BYTES) -> str:
    if not path.is_file():
        return ""
    with path.open("rb") as fh:
        size = fh.seek(0, 2)
        start = max(0, size - max_bytes)
        fh.seek(start)
        raw = fh.read()
    text = raw.decode("utf-8", errors="replace")
    if start > 0 and "\n" in text:
        text = text.split("\n", 1)[1]
    return text


def _parse_unifi_log(text: str) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []
    cur: dict[str, Any] | None = None

    for line in text.splitlines():
        m = UNIFI_LINE_RE.match(line)
        if m:
            if cur is not None:
                entries.append(_finalize(cur))
            ts, thread, raw_lvl, comp, msg = m.groups()
            cur = {
                "ts": ts,
                "time": _short_ts(ts),
                "level": _normalize_level(raw_lvl),
                "component": comp,
                "thread": thread,
                "message": msg.strip(),
                "details": [],
            }
        elif cur is not None and line.strip():
            cur["details"].append(line)

    if cur is not None:
        entries.append(_finalize(cur))
    return entries


def _finalize(cur: dict[str, Any]) -> dict[str, str]:
    detail_lines: list[str] = cur["details"]
    details = "\n".join(detail_lines)
    if len(details) > MAX_DETAILS_CHARS:
        details = details[:MAX_DETAILS_CHARS] + "\n..."
    return {
        "ts": cur["ts"],
        "time": cur["time"],
        "level": cur["level"],
        "component": cur["component"],
        "message": cur["message"],
        "details": details,
    }


def _parse_mongod_log(text: str) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []
    for line in text.splitlines():
        line = line.strip()
        if not line or not line.startswith("{"):
            continue
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue
        t_field = obj.get("t")
        raw_ts = t_field.get("$date", "") if isinstance(t_field, dict) else str(t_field or "")
        level = _normalize_level(str(obj.get("s") or "I"))
        comp = str(obj.get("c") or "mongod")
        msg = str(obj.get("msg") or "").strip()
        attr = obj.get("attr")
        details = ""
        if attr:
            details = json.dumps(attr, ensure_ascii=False)
            if len(details) > MAX_DETAILS_CHARS:
                details = details[:MAX_DETAILS_CHARS] + "..."
        entries.append(
            {
                "ts": raw_ts,
                "time": _short_ts(raw_ts),
                "level": level,
                "component": comp,
                "message": msg,
                "details": details,
            }
        )
    return entries


def read_controller_log(
    source: str = "server",
    level: str = "all",
    limit: int = DEFAULT_LIMIT,
    logs_dir: Path = LOGS_DIR,
    max_bytes: int = MAX_TAIL_BYTES,
) -> dict[str, Any]:
    src = source if source in LOG_FILES else "server"
    lvl = level if (level == "all" or level in LEVEL_RANK) else "all"
    path = Path(logs_dir) / LOG_FILES[src]

    text = _read_tail_text(path, max_bytes=max_bytes)
    parsed = _parse_mongod_log(text) if src == "mongod" else _parse_unifi_log(text)

    counts = {k: 0 for k in LEVEL_RANK}
    for entry in parsed:
        k = entry["level"]
        if k in counts:
            counts[k] += 1

    if lvl == "all":
        filtered = parsed
    else:
        min_rank = LEVEL_RANK[lvl]
        filtered = [e for e in parsed if LEVEL_RANK.get(e["level"], 0) >= min_rank]

    filtered.reverse()  # newest first
    capped = filtered[: max(1, min(limit, 500))]

    return {
        "status": "ok",
        "source": src,
        "level": lvl,
        "total": len(filtered),
        "counts": counts,
        "entries": capped,
    }


def main(argv: list[str] | None = None) -> int:
    args = argv if argv is not None else sys.argv[1:]
    source = args[0] if len(args) >= 1 else "server"
    level = args[1] if len(args) >= 2 else "all"
    json.dump(read_controller_log(source=source, level=level), sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
