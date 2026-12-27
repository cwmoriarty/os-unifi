#!/usr/local/bin/python3
"""List UniFi local admins or apply a SHA-512 password reset in MongoDB (ace.admin)."""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path
from typing import Any, Callable

DEFAULT_PAYLOAD_FILE = Path("/var/run/unifi-pwreset.json")


def _default_client(host: str, port: int) -> Any:
    import pymongo  # type: ignore[import-not-found]

    return pymongo.MongoClient(host, port, serverSelectionTimeoutMS=2500, directConnection=True)


def list_admins(
    host: str = "127.0.0.1",
    port: int = 27117,
    client_factory: Callable[..., Any] | None = None,
) -> dict[str, Any]:
    factory = client_factory or _default_client
    try:
        client = factory(host, port)
    except ImportError:
        return {"status": "error", "admins": [], "error": "pymongo is not installed."}
    except Exception as exc:
        return {"status": "error", "admins": [], "error": f"UniFi MongoDB unreachable: {exc}"}

    try:
        admins: list[dict[str, str]] = []
        for doc in client["ace"]["admin"].find({}, {"name": 1, "email": 1}):
            name = str(doc.get("name") or "").strip()
            if not name:
                continue
            admins.append({"name": name, "email": str(doc.get("email") or "").strip()})
        return {"status": "ok", "admins": admins}
    except Exception as exc:
        return {
            "status": "error",
            "admins": [],
            "error": f"Unable to read UniFi admins (is UniFi running?): {exc}",
        }
    finally:
        try:
            client.close()
        except Exception:
            pass


def apply_password_reset(
    payload_file: Path = DEFAULT_PAYLOAD_FILE,
    host: str = "127.0.0.1",
    port: int = 27117,
    client_factory: Callable[..., Any] | None = None,
) -> dict[str, Any]:
    payload_file = Path(payload_file)
    if not payload_file.is_file():
        return {"status": "error", "error": "No pending password reset payload."}

    try:
        raw = payload_file.read_text(encoding="utf-8")
        data = json.loads(raw)
    except Exception as exc:
        return {"status": "error", "error": f"Invalid reset payload: {exc}"}
    finally:
        try:
            payload_file.unlink(missing_ok=True)
        except OSError:
            pass

    username = str(data.get("username") or "").strip()
    x_shadow = str(data.get("x_shadow") or "").strip()

    if not username:
        return {"status": "error", "error": "Missing admin username."}
    if not x_shadow.startswith("$6$") or len(x_shadow) < 60:
        return {"status": "error", "error": "Invalid SHA-512 password hash."}

    factory = client_factory or _default_client
    try:
        client = factory(host, port)
    except ImportError:
        return {"status": "error", "error": "pymongo is not installed."}
    except Exception as exc:
        return {"status": "error", "error": f"UniFi MongoDB unreachable: {exc}"}

    try:
        res = client["ace"]["admin"].update_one(
            {"name": username},
            {"$set": {"x_shadow": x_shadow, "requires_new_password": False}},
        )
        if getattr(res, "matched_count", 0) == 0:
            return {"status": "error", "error": f"Admin user '{username}' not found."}
        return {"status": "ok", "username": username}
    except Exception as exc:
        return {
            "status": "error",
            "error": f"Failed to update password (is UniFi running?): {exc}",
        }
    finally:
        try:
            client.close()
        except Exception:
            pass


def main(argv: list[str] | None = None) -> int:
    args = argv if argv is not None else sys.argv[1:]
    cmd = args[0] if args else "list"
    payload_path = Path(os.environ.get("UNIFI_PWRESET_FILE", str(DEFAULT_PAYLOAD_FILE)))

    if cmd == "list":
        result = list_admins()
    elif cmd == "apply":
        result = apply_password_reset(payload_file=payload_path)
    else:
        result = {"status": "error", "error": f"Unknown command: {cmd}"}

    json.dump(result, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
