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

import admin_password  # noqa: E402
import check_updates  # noqa: E402
import compact_db  # noqa: E402
import controller_info  # noqa: E402
import controller_log  # noqa: E402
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

    def test_controller_info_formats_uptime_and_reads_manifest(self) -> None:
        self.assertEqual(controller_info.format_uptime(45), "less than a minute")
        self.assertEqual(controller_info.format_uptime(60), "1 minute")
        self.assertEqual(controller_info.format_uptime(1800), "30 minutes")
        self.assertEqual(controller_info.format_uptime(3660), "1 hour, 1 minute")
        self.assertEqual(controller_info.format_uptime(90000), "1 day, 1 hour")

        with tempfile.TemporaryDirectory() as td:
            unifi_dir = pathlib.Path(td)
            manifest = unifi_dir / "webapps/ROOT/app-unifi/manifest.json"
            manifest.parent.mkdir(parents=True)
            manifest.write_text('{"version": "11.1.61"}', encoding="utf-8")
            info = controller_info.collect_info(
                unifi_dir,
                unifi_dir / "missing.pid",
                skip_pkg=True,
                skip_http=True,
            )
            self.assertEqual(info["status"], "stopped")
            self.assertFalse(info["running"])
            self.assertEqual(info["version"], "11.1.61")

    def test_check_updates_picks_latest_uos_deb13_release(self) -> None:
        entries = [
            {"version": "10.6.111", "platform": "debian", "channel": "release"},
            {"version": "11.2.0", "platform": "unifi-os-console", "channel": "release"},
            {"version": "11.1.61", "platform": "uos-deb13-amd64", "channel": "release"},
            {"version": "11.1.61", "platform": "uos-deb13-arm64", "channel": "release"},
        ]
        best = check_updates.pick_latest_release(entries, arch="amd64")
        self.assertIsNotNone(best)
        assert best is not None
        self.assertEqual(best["version"], "11.1.61")
        self.assertEqual(best["platform"], "uos-deb13-amd64")

        best_arm = check_updates.pick_latest_release(entries, arch="arm64")
        self.assertIsNotNone(best_arm)
        assert best_arm is not None
        self.assertEqual(best_arm["platform"], "uos-deb13-arm64")

    def test_admin_password_list_and_apply_cleans_payload_file(self) -> None:
        updated: list[tuple[dict[str, str], dict[str, dict[str, object]]]] = []

        class FakeResult:
            matched_count = 1

        class FakeAdminColl:
            def find(self, query: dict, proj: dict) -> list[dict[str, str]]:
                return [{"name": "cwmoriarty", "email": "cwm@cwmoriarty.com"}]

            def update_one(self, flt: dict[str, str], upd: dict[str, dict[str, object]]) -> FakeResult:
                updated.append((flt, upd))
                return FakeResult()

        class FakeDB:
            def __getitem__(self, name: str) -> FakeAdminColl:
                assert name == "admin"
                return FakeAdminColl()

        class FakeClient:
            def __getitem__(self, name: str) -> FakeDB:
                assert name == "ace"
                return FakeDB()

            def close(self) -> None:
                pass

        listed = admin_password.list_admins(client_factory=lambda *a, **kw: FakeClient())
        self.assertEqual(listed["status"], "ok")
        self.assertEqual(listed["admins"], [{"name": "cwmoriarty", "email": "cwm@cwmoriarty.com"}])

        with tempfile.TemporaryDirectory() as td:
            payload = pathlib.Path(td) / "pwreset.json"
            fake_hash = "$6$" + ("a" * 16) + "$" + ("b" * 86)
            payload.write_text(
                f'{{"username": "cwmoriarty", "x_shadow": "{fake_hash}"}}',
                encoding="utf-8",
            )
            res = admin_password.apply_password_reset(
                payload_file=payload,
                client_factory=lambda *a, **kw: FakeClient(),
            )
            self.assertEqual(res, {"status": "ok", "username": "cwmoriarty"})
            self.assertFalse(payload.exists(), "payload file must be deleted after apply")
            self.assertEqual(
                updated,
                [({"name": "cwmoriarty"}, {"$set": {"x_shadow": fake_hash, "requires_new_password": False}})],
            )

            # Reject non-SHA512 hashes and still delete payload file
            payload.write_text('{"username": "cwmoriarty", "x_shadow": "plaintext"}', encoding="utf-8")
            bad = admin_password.apply_password_reset(
                payload_file=payload,
                client_factory=lambda *a, **kw: FakeClient(),
            )
            self.assertEqual(bad["status"], "error")
            self.assertFalse(payload.exists())

    def test_controller_log_parses_unifi_stack_traces_and_filters_levels(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            logs_dir = pathlib.Path(td)
            (logs_dir / "server.log").write_text(
                "[2026-12-27T10:00:01,000-05:00] <main> INFO  system - Controller started\n"
                "[2026-12-27T10:00:02,000-05:00] <ulp> WARN  system - Slow response\n"
                "\tat com.ubnt.Foo.bar(Unknown Source)\n"
                "[2026-12-27T10:00:03,000-05:00] <api> ERROR api - Failed request\n"
                "[2026-12-27T10:00:04,000-05:00] <jvm> FATAL system - Out of memory\n",
                encoding="utf-8",
            )
            all_res = controller_log.read_controller_log(source="server", level="all", logs_dir=logs_dir)
            self.assertEqual(all_res["status"], "ok")
            self.assertEqual(all_res["counts"], {"critical": 1, "error": 1, "warn": 1, "info": 1, "debug": 0})
            self.assertEqual([e["level"] for e in all_res["entries"]], ["critical", "error", "warn", "info"])
            self.assertIn("com.ubnt.Foo.bar", all_res["entries"][2]["details"])

            crit_only = controller_log.read_controller_log(source="server", level="critical", logs_dir=logs_dir)
            self.assertEqual([e["level"] for e in crit_only["entries"]], ["critical"])

            err_plus = controller_log.read_controller_log(source="server", level="error", logs_dir=logs_dir)
            self.assertEqual([e["level"] for e in err_plus["entries"]], ["critical", "error"])

            (logs_dir / "mongod.log").write_text(
                '{"t":{"$date":"2026-12-27T10:01:00.000-05:00"},"s":"I","c":"NETWORK","msg":"Listening"}\n'
                '{"t":{"$date":"2026-12-27T10:01:05.000-05:00"},"s":"E","c":"STORAGE","msg":"Disk error","attr":{"code":28}}\n',
                encoding="utf-8",
            )
            mongo_err = controller_log.read_controller_log(source="mongod", level="error", logs_dir=logs_dir)
            self.assertEqual(mongo_err["counts"]["info"], 1)
            self.assertEqual(mongo_err["counts"]["error"], 1)
            self.assertEqual(len(mongo_err["entries"]), 1)
            self.assertEqual(mongo_err["entries"][0]["component"], "STORAGE")
            self.assertIn('"code": 28', mongo_err["entries"][0]["details"])


if __name__ == "__main__":
    unittest.main()
