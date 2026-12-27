from __future__ import annotations

import configparser
import pathlib
import subprocess
import unittest
import xml.etree.ElementTree as ET

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]


class MvcAndRcTests(unittest.TestCase):
    def test_rc_d_unifi_syntax_and_required_jvm_flags(self) -> None:
        rc = REPO_ROOT / "rc.d/unifi"
        self.assertTrue(rc.is_file(), "rc.d/unifi must exist")
        subprocess.run(["/bin/sh", "-n", str(rc)], check=True)
        body = rc.read_text(encoding="utf-8")
        for expected in (
            "# PROVIDE: unifi",
            "# REQUIRE: LOGIN",
            "# KEYWORD: shutdown",
            "-Dunifi.core.enabled=false",
            "-Dunifi.active.db.mode=mongo",
            "-Dorg.xerial.snappy.lib.path=/usr/local/lib",
            "-Dorg.xerial.snappy.lib.name=libsnappyjava.so",
            "--add-opens java.base/java.time=ALL-UNNAMED",
            "-jar ${unifi_chdir}/lib/ace.jar ${unifi_launcher_args}",
            "run/mongod.pid",
            "sync_props.py",
        ):
            self.assertIn(expected, body)

    def test_xml_models_and_forms_are_valid_and_complete(self) -> None:
        model_xml = REPO_ROOT / "src/opnsense/mvc/app/models/OPNsense/Unifi/General.xml"
        form_xml = REPO_ROOT / "src/opnsense/mvc/app/controllers/OPNsense/Unifi/forms/general.xml"
        menu_xml = REPO_ROOT / "src/opnsense/mvc/app/models/OPNsense/Unifi/Menu/Menu.xml"
        acl_xml = REPO_ROOT / "src/opnsense/mvc/app/models/OPNsense/Unifi/ACL/ACL.xml"

        for p in (model_xml, form_xml, menu_xml, acl_xml):
            self.assertTrue(p.is_file(), f"Missing XML file: {p}")
            ET.parse(p)

        model_root = ET.parse(model_xml).getroot()
        self.assertEqual(model_root.findtext("mount"), "//OPNsense/unifi/general")
        items = model_root.find("items")
        assert items is not None
        item_names = {child.tag for child in items}
        required_fields = {
            "enabled",
            "scheduler_enabled",
            "schedule_mode",
            "weekly_bitmap",
            "schedule_start_hour",
            "schedule_stop_hour",
            "days_mon",
            "days_tue",
            "days_wed",
            "days_thu",
            "days_fri",
            "days_sat",
            "days_sun",
            "jvm_max_heap",
            "mongo_quiet",
            "port_inform",
            "port_gui",
        }
        self.assertTrue(required_fields.issubset(item_names))

    def test_actions_unifi_conf_defines_all_configd_actions(self) -> None:
        actions_path = REPO_ROOT / "src/opnsense/service/conf/actions.d/actions_unifi.conf"
        self.assertTrue(actions_path.is_file())
        cp = configparser.ConfigParser(interpolation=None)
        cp.read(actions_path, encoding="utf-8")
        for sec in (
            "start",
            "stop",
            "restart",
            "status",
            "truncate_log",
            "compact_db",
            "list_admins",
            "reset_password",
            "log",
            "version",
            "info",
            "check_updates",
            "upgrade",
            "upgrade_status",
            "reconcile_schedule",
            "reconcile_restart",
        ):
            self.assertIn(sec, cp.sections())
            self.assertTrue(cp[sec].get("command", "").strip())

    def test_general_volt_includes_milkweed_accent_and_accessible_weekly_grid(self) -> None:
        volt = REPO_ROOT / "src/opnsense/mvc/app/views/OPNsense/Unifi/general.volt"
        self.assertTrue(volt.is_file())
        html = volt.read_text(encoding="utf-8")
        for token in (
            "#2d6a4f",
            "#74c69d",
            'role="grid"',
            "getBoundingClientRect",
            "updateServiceControlUI('unifi')",
            "/api/unifi/service/info",
            "/api/unifi/service/checkUpdates",
            "/api/unifi/service/upgrade",
            "/api/unifi/service/upgradeStatus",
            "os_unifi_version_modal",
            "/api/unifi/service/compactDb",
            "/api/unifi/service/truncateLog",
            "/api/unifi/service/admins",
            "/api/unifi/service/resetPassword",
            "/api/unifi/service/log",
            "os_unifi_reset_pw_modal",
            "os_unifi_log_level",
        ):
            self.assertIn(token, html)


if __name__ == "__main__":
    unittest.main()
