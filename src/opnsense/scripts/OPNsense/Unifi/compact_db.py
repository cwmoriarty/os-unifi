#!/usr/bin/env python3
"""Compact UniFi MongoDB WiredTiger collections on 127.0.0.1:27117 (MongoDB 7.0+ compatible)."""

from __future__ import annotations

import shutil
import subprocess
import sys
from typing import Any, Callable


def compact_mongodb(
    host: str = "127.0.0.1",
    port: int = 27117,
    dbs: tuple[str, ...] = ("ace", "ace_stat"),
    client_factory: Callable[..., Any] | None = None,
) -> list[str]:
    if client_factory is None:
        import pymongo  # type: ignore[import-not-found]

        client_factory = lambda h, p: pymongo.MongoClient(
            h, p, serverSelectionTimeoutMS=2500, directConnection=True
        )

    compacted: list[str] = []
    client = client_factory(host, port)
    try:
        for db_name in dbs:
            db = client[db_name]
            for coll in db.list_collection_names():
                if coll.startswith("system."):
                    continue
                try:
                    db.command({"compact": coll})
                    compacted.append(f"{db_name}.{coll}")
                except Exception:
                    continue
    finally:
        client.close()
    return compacted


def main() -> int:
    try:
        cols = compact_mongodb()
        print(f"Compacted {len(cols)} collections")
        return 0
    except ImportError:
        for cli in ("mongosh", "mongo"):
            bin_path = shutil.which(cli)
            if bin_path:
                subprocess.run(
                    [
                        bin_path,
                        "--quiet",
                        "--eval",
                        "db.getCollectionNames().forEach(function(c){if(!c.startsWith('system.'))db.runCommand({compact:c});})",
                        "127.0.0.1:27117/ace",
                    ],
                    check=False,
                )
                print(f"Database compaction triggered via {cli}")
                return 0
        print("pymongo / mongosh not available; start UniFi before compacting")
        return 1
    except Exception as exc:
        print(f"Compaction skipped (UniFi MongoDB not reachable): {exc}")
        return 0


if __name__ == "__main__":
    sys.exit(main())
