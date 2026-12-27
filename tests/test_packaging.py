from __future__ import annotations

import json
import os
import pathlib
import subprocess
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]


class PackagingTests(unittest.TestCase):
    def test_stage_tree_generates_valid_manifest_plist_and_preserves_data_dir(self) -> None:
        stage_script = REPO_ROOT / "scripts/stage_tree.sh"
        self.assertTrue(stage_script.is_file(), "scripts/stage_tree.sh must exist")
        subprocess.run(["/bin/sh", "-n", str(stage_script)], check=True)

        with tempfile.TemporaryDirectory() as td:
            tmp = pathlib.Path(td)
            fake_unifi = tmp / "build_unifi"
            (fake_unifi / "lib").mkdir(parents=True)
            (fake_unifi / "webapps/ROOT/app-unifi").mkdir(parents=True)
            (fake_unifi / "webapps/ROOT/WEB-INF").mkdir(parents=True)
            (fake_unifi / "lib/ace.jar").write_bytes(b"FAKE_JAR")
            (fake_unifi / "webapps/ROOT/app-unifi/manifest.json").write_text(
                '{"version":"11.1.61.0-ga2f7"}', encoding="utf-8"
            )
            (fake_unifi / "webapps/ROOT/WEB-INF/urlrewrite.xml").write_text(
                "<urlrewrite>\n"
                "    <rule>\n"
                "        <from>^/manage/.*$</from>\n"
                "        <to>/app-unifi/index.html</to>\n"
                "    </rule>\n"
                "</urlrewrite>\n",
                encoding="utf-8",
            )
            stage_dir = tmp / "stage"

            subprocess.run(
                [
                    "/bin/sh",
                    str(stage_script),
                    "--repo-root",
                    str(REPO_ROOT),
                    "--unifi-build",
                    str(fake_unifi),
                    "--stage-dir",
                    str(stage_dir),
                    "--version",
                    "11.1.61",
                ],
                check=True,
            )

            manifest = json.loads((stage_dir / "+MANIFEST").read_text(encoding="utf-8"))
            self.assertEqual(manifest["name"], "os-unifi-cwmoriarty")
            self.assertEqual(manifest["version"], "11.1.61")
            self.assertEqual(manifest["origin"], "opnsense/os-unifi-cwmoriarty")
            self.assertNotIn("conflicts", manifest)
            for dep in ("openjdk25", "mongodb70", "snappyjava", "python313", "py313-pymongo"):
                self.assertIn(dep, manifest["deps"])

            mongod_link = stage_dir / "usr/local/share/java/unifi/bin/mongod"
            self.assertTrue(mongod_link.is_symlink())
            self.assertEqual(os.readlink(mongod_link), "/usr/local/bin/mongod")

            rc_staged = stage_dir / "usr/local/etc/rc.d/unifi"
            self.assertTrue(os.access(rc_staged, os.X_OK))

            plist_lines = (stage_dir / "plist").read_text(encoding="utf-8").splitlines()
            self.assertIn("/usr/local/share/java/unifi/lib/ace.jar", plist_lines)
            self.assertIn("/usr/local/share/java/unifi/webapps/ROOT/app-unifi/login.html", plist_lines)
            rewrite_txt = (
                stage_dir / "usr/local/share/java/unifi/webapps/ROOT/WEB-INF/urlrewrite.xml"
            ).read_text(encoding="utf-8")
            self.assertIn("/app-unifi/login.html", rewrite_txt)
            self.assertLess(
                rewrite_txt.index("^/manage/account/login.*$"),
                rewrite_txt.index("^/manage/.*$"),
            )
            self.assertIn("/usr/local/share/java/unifi/bin/mongod", plist_lines)
            self.assertIn("/usr/local/etc/rc.d/unifi", plist_lines)
            self.assertIn("/usr/local/opnsense/mvc/app/views/OPNsense/Unifi/general.volt", plist_lines)
            self.assertIn("/usr/local/share/os-unifi-cwmoriarty/scripts/resolve_and_extract.py", plist_lines)
            self.assertIn("/usr/local/opnsense/version/unifi", plist_lines)
            ver_meta = json.loads((stage_dir / "usr/local/opnsense/version/unifi").read_text(encoding="utf-8"))
            self.assertEqual(ver_meta["product_id"], "os-unifi-cwmoriarty")
            self.assertIn("product_abi", ver_meta)
            self.assertNotIn("product_ABI", ver_meta)
            for line in plist_lines:
                self.assertFalse(
                    line.startswith("/usr/local/share/java/unifi/data"),
                    f"plist must never own data/: {line}",
                )

            for hook in ("+POST_INSTALL", "+PRE_DEINSTALL", "+POST_DEINSTALL"):
                hp = stage_dir / hook
                self.assertTrue(hp.is_file(), f"Missing {hook}")
                subprocess.run(["/bin/sh", "-n", str(hp)], check=True)

            # Also verify relative --unifi-build and --stage-dir paths (as invoked by Makefile)
            subprocess.run(
                [
                    "/bin/sh",
                    str(stage_script),
                    "--repo-root",
                    str(REPO_ROOT),
                    "--unifi-build",
                    "build_unifi",
                    "--stage-dir",
                    "rel_stage",
                    "--version",
                    "11.1.61",
                ],
                cwd=str(tmp),
                check=True,
            )
            self.assertTrue((tmp / "rel_stage/+MANIFEST").is_file())

    def test_remote_scripts_pass_shell_syntax_check(self) -> None:
        for rel in (
            "install.sh",
            "scripts/remote_verify.sh",
            "scripts/remote_deploy.sh",
            "src/opnsense/scripts/OPNsense/Unifi/upgrade.sh",
        ):
            p = REPO_ROOT / rel
            self.assertTrue(p.is_file(), f"Missing {rel}")
            subprocess.run(["/bin/sh", "-n", str(p)], check=True)


if __name__ == "__main__":
    unittest.main()
