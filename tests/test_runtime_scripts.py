from __future__ import annotations

import pathlib
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
UNIFI_SCRIPTS_DIR = REPO_ROOT / "src/opnsense/scripts/OPNsense/Unifi"
if str(UNIFI_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(UNIFI_SCRIPTS_DIR))

import compact_db  # noqa: E402
import sync_props  # noqa: E402


class RuntimeScriptTests(unittest.TestCase):
    def test_sync_system_properties_preserves_uuid_and_comments(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            props = pathlib.Path(td) / "system.properties"
            props.write_text(
                "## system.properties\n"
                "is_default=false\n"
                "uuid=5236bf6c-21c1-4701-8f1b-a6f07f8a1d35\n"
                "unifi.https.port=8443\n",
                encoding="utf-8",
            )
            sync_props.sync_system_properties(
                props,
                {"unifi.http.port": "8081", "unifi.https.port": "8444"},
            )
            text = props.read_text(encoding="utf-8")
            self.assertIn("## system.properties\n", text)
            self.assertIn("uuid=5236bf6c-21c1-4701-8f1b-a6f07f8a1d35\n", text)
            self.assertIn("is_default=false\n", text)
            self.assertIn("unifi.https.port=8444\n", text)
            self.assertIn("unifi.http.port=8081\n", text)
            self.assertNotIn("8443", text)

    def test_sync_props_rejects_invalid_port(self) -> None:
        with self.assertRaises(ValueError):
            sync_props.validate_port("70000")
        with self.assertRaises(ValueError):
            sync_props.validate_port("0")
        with self.assertRaises(ValueError):
            sync_props.validate_port("not-a-port")
        self.assertEqual(sync_props.validate_port("8443"), 8443)

    def test_compact_mongodb_compacts_user_collections(self) -> None:
        calls: list[tuple[str, str]] = []

        class FakeDB:
            def __init__(self, name: str, colls: list[str]) -> None:
                self.name = name
                self._colls = colls

            def list_collection_names(self) -> list[str]:
                return self._colls

            def command(self, cmd: dict[str, str]) -> dict[str, int]:
                calls.append((self.name, cmd["compact"]))
                return {"ok": 1}

        class FakeClient:
            def __getitem__(self, name: str) -> FakeDB:
                if name == "ace":
                    return FakeDB("ace", ["session", "system.indexes", "event"])
                return FakeDB("ace_stat", ["stat_hourly"])

            def close(self) -> None:
                pass

        compacted = compact_db.compact_mongodb(client_factory=lambda *a, **kw: FakeClient())
        self.assertEqual(compacted, ["ace.session", "ace.event", "ace_stat.stat_hourly"])
        self.assertEqual(
            calls,
            [("ace", "session"), ("ace", "event"), ("ace_stat", "stat_hourly")],
        )

    def test_version_sh_reads_manifest_json(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            unifi_dir = pathlib.Path(td)
            manifest = unifi_dir / "webapps/ROOT/app-unifi/manifest.json"
            manifest.parent.mkdir(parents=True)
            manifest.write_text('{"version": "11.1.61.0-ga2f74fef8"}', encoding="utf-8")

            script = UNIFI_SCRIPTS_DIR / "version.sh"
            res = subprocess.run(
                ["/bin/sh", str(script)],
                env={"UNIFI_BASEDIR": str(unifi_dir), "UNIFI_SKIP_PKG": "1"},
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.stdout.strip(), "11.1.61")


if __name__ == "__main__":
    unittest.main()
