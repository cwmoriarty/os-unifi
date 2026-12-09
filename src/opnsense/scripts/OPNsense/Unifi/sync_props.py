#!/usr/bin/env python3
"""Atomically synchronize OPNsense port settings into UniFi data/system.properties."""

from __future__ import annotations

import argparse
import os
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

DEFAULT_DATA_DIR = "/usr/local/share/java/unifi/data"
DEFAULT_CONFIG_XML = "/conf/config.xml"


def validate_port(value: str | int) -> int:
    try:
        port = int(str(value).strip())
    except (TypeError, ValueError) as exc:
        raise ValueError(f"Invalid port {value!r}") from exc
    if not (1 <= port <= 65535):
        raise ValueError(f"Port out of range (1..65535): {port}")
    return port


def sync_system_properties(props_path: pathlib.Path, updates: dict[str, str]) -> None:
    """Update key=value entries in system.properties atomically without losing existing keys."""
    props_path = pathlib.Path(props_path)
    props_path.parent.mkdir(parents=True, exist_ok=True)

    existing_lines: list[str] = []
    st_uid = st_gid = None
    st_mode = 0o640
    if props_path.is_file():
        existing_lines = props_path.read_text(encoding="utf-8", errors="replace").splitlines(
            keepends=True
        )
        st = props_path.stat()
        st_uid, st_gid, st_mode = st.st_uid, st.st_gid, st.st_mode & 0o777

    remaining = dict(updates)
    out_lines: list[str] = []
    key_patterns = {
        k: re.compile(rf"^\s*{re.escape(k)}\s*=") for k in updates
    }

    for line in existing_lines:
        stripped = line.lstrip()
        if stripped.startswith(("#", ";", "!")):
            out_lines.append(line)
            continue
        matched_key = None
        for k, pat in key_patterns.items():
            if pat.match(line):
                matched_key = k
                break
        if matched_key is not None:
            if matched_key in remaining:
                out_lines.append(f"{matched_key}={remaining.pop(matched_key)}\n")
        else:
            out_lines.append(line)

    if out_lines and not out_lines[-1].endswith("\n"):
        out_lines[-1] += "\n"

    for k, v in remaining.items():
        out_lines.append(f"{k}={v}\n")

    tmp_path = props_path.with_name(f".{props_path.name}.tmp.{os.getpid()}")
    try:
        tmp_path.write_text("".join(out_lines), encoding="utf-8")
        os.chmod(tmp_path, st_mode)
        if st_uid is not None and st_gid is not None and hasattr(os, "chown"):
            try:
                os.chown(tmp_path, st_uid, st_gid)
            except PermissionError:
                pass
        os.replace(tmp_path, props_path)
    except BaseException:
        tmp_path.unlink(missing_ok=True)
        raise


def read_ports_from_config_xml(config_xml: pathlib.Path) -> dict[str, str]:
    updates: dict[str, str] = {}
    if not config_xml.is_file():
        return updates
    tree = ET.parse(config_xml)
    general = tree.find("./OPNsense/unifi/general")
    if general is None:
        return updates
    inform_el = general.find("port_inform")
    gui_el = general.find("port_gui")
    if inform_el is not None and (inform_el.text or "").strip():
        updates["unifi.http.port"] = str(validate_port(inform_el.text))
    if gui_el is not None and (gui_el.text or "").strip():
        updates["unifi.https.port"] = str(validate_port(gui_el.text))
    return updates


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", default=DEFAULT_DATA_DIR)
    parser.add_argument("--from-config", default="")
    parser.add_argument("--http-port", default="")
    parser.add_argument("--https-port", default="")
    args = parser.parse_args(argv)

    updates: dict[str, str] = {}
    if args.from_config:
        updates.update(read_ports_from_config_xml(pathlib.Path(args.from_config)))
    if args.http_port:
        updates["unifi.http.port"] = str(validate_port(args.http_port))
    if args.https_port:
        updates["unifi.https.port"] = str(validate_port(args.https_port))

    if updates:
        props_file = pathlib.Path(args.data_dir) / "system.properties"
        sync_system_properties(props_file, updates)
    return 0


if __name__ == "__main__":
    sys.exit(main())
