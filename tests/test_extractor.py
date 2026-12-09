from __future__ import annotations

import hashlib
import io
import json
import lzma
import pathlib
import sys
import tarfile
import tempfile
import unittest
import zipfile

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parents[1] / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import resolve_and_extract as rex  # noqa: E402


def _make_ar_member(name: str, payload: bytes) -> bytes:
    header = (
        f"{name:<16}"
        f"{'0':<12}"
        f"{'0':<6}"
        f"{'0':<6}"
        f"{'100644':<8}"
        f"{len(payload):<10}"
        "`\n"
    ).encode("ascii")
    assert len(header) == 60
    pad = b"\n" if (len(payload) % 2 == 1) else b""
    return header + payload + pad


def _build_tar_bytes(entries: dict[str, bytes], xz: bool = False) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tf:
        for name, data in entries.items():
            info = tarfile.TarInfo(name=name)
            info.size = len(data)
            info.mode = 0o755 if name.endswith(".init") else 0o644
            tf.addfile(info, io.BytesIO(data))
    raw = buf.getvalue()
    return lzma.compress(raw) if xz else raw


class ExtractorTests(unittest.TestCase):
    def test_extract_unifi_from_deb_handles_odd_padding_gnu_slash_and_strips_linux_binaries(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = pathlib.Path(td)
            control_bytes = _build_tar_bytes({"./control": b"Package: unifi\nVersion: 11.1.61-38169-1\n"})
            assert len(control_bytes) >= 1
            # Force odd-length member before data.tar.xz/ to exercise 1-byte ar alignment
            odd_debian_binary = b"2.0\n "  # 5 bytes (odd)
            data_xz = _build_tar_bytes(
                {
                    "./usr/lib/unifi/lib/ace.jar": b"FAKE_ACE_JAR",
                    "./usr/lib/unifi/webapps/ROOT/app-unifi/manifest.json": b'{"version":"11.1.61.0-g1234"}',
                    "./usr/lib/unifi/lib/native/Linux/x86_64/libubnt_webrtc_jni.so": b"ELF_LINUX",
                    "./usr/lib/unifi/bin/mongod": b"ELF_MONGOD",
                    "./usr/lib/unifi/bin/unifi.init": b"#!/bin/sh\n",
                    "./etc/systemd/system/unifi.service": b"[Unit]\n",
                },
                xz=True,
            )
            deb_bytes = (
                b"!<arch>\n"
                + _make_ar_member("debian-binary/", odd_debian_binary)
                + _make_ar_member("control.tar/", control_bytes)
                + _make_ar_member("data.tar.xz/", data_xz)
            )
            deb_path = tmp / "unifi.deb"
            deb_path.write_bytes(deb_bytes)

            out_dir = tmp / "unifi_out"
            rex.extract_unifi_from_deb(deb_path, out_dir)

            self.assertEqual((out_dir / "lib/ace.jar").read_bytes(), b"FAKE_ACE_JAR")
            self.assertTrue((out_dir / "webapps/ROOT/app-unifi/manifest.json").is_file())
            self.assertFalse((out_dir / "lib/native").exists())
            self.assertFalse((out_dir / "bin/mongod").exists())
            self.assertFalse((out_dir / "etc").exists())

    def test_verify_sha256_accepts_match_and_rejects_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = pathlib.Path(td) / "artifact.bin"
            p.write_bytes(b"opnsense-unifi-11")
            expected = hashlib.sha256(b"opnsense-unifi-11").hexdigest()
            self.assertEqual(rex.verify_sha256(p, expected), expected)
            with self.assertRaises(ValueError):
                rex.verify_sha256(p, "0" * 64)

    def test_extract_unifi_from_uosserver_applies_whiteouts_and_blocks_traversal(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = pathlib.Path(td)
            layer1 = _build_tar_bytes(
                {
                    "usr/lib/unifi/lib/ace.jar": b"OLD_ACE",
                    "usr/lib/unifi/lib/obsolete.jar": b"DELETE_ME",
                    "usr/lib/unifi/webapps/old/stale.js": b"STALE",
                    "usr/lib/unifi/lib/native/Linux/libfoo.so": b"LINUX_SO",
                    "usr/share/unifi-core/app.js": b"IGNORE_OUTSIDE",
                }
            )
            layer2 = _build_tar_bytes(
                {
                    "usr/lib/unifi/lib/ace.jar": b"NEW_ACE_11_1_61",
                    "usr/lib/unifi/lib/.wh.obsolete.jar": b"",
                    "usr/lib/unifi/webapps/old/.wh..wh..opq": b"",
                    "usr/lib/unifi/webapps/old/fresh.js": b"FRESH",
                    "usr/lib/unifi/../../escape.txt": b"NO_ESCAPE",
                }
            )

            img_buf = io.BytesIO()
            with tarfile.open(fileobj=img_buf, mode="w") as img_tf:
                for name, data in {
                    "manifest.json": json.dumps(
                        [{"Config": "cfg.json", "Layers": ["blobs/layer1.tar", "blobs/layer2.tar"]}]
                    ).encode(),
                    "cfg.json": b'{"architecture":"amd64"}',
                    "blobs/layer1.tar": layer1,
                    "blobs/layer2.tar": layer2,
                }.items():
                    ti = tarfile.TarInfo(name=name)
                    ti.size = len(data)
                    img_tf.addfile(ti, io.BytesIO(data))

            zip_buf = io.BytesIO()
            with zipfile.ZipFile(zip_buf, mode="w") as zf:
                zf.writestr("image.tar", img_buf.getvalue())

            installer_path = tmp / "uosserver-6.0.24-x64"
            # Prepend fake Linux ELF header bytes before ZIP payload
            installer_path.write_bytes(b"\x7fELF_FAKE_STUB_HEADER" + zip_buf.getvalue())

            out_dir = tmp / "extracted_unifi"
            rex.extract_unifi_from_uosserver(installer_path, out_dir)

            self.assertEqual((out_dir / "lib/ace.jar").read_bytes(), b"NEW_ACE_11_1_61")
            self.assertFalse((out_dir / "lib/obsolete.jar").exists())
            self.assertFalse((out_dir / "webapps/old/stale.js").exists())
            self.assertEqual((out_dir / "webapps/old/fresh.js").read_bytes(), b"FRESH")
            self.assertFalse((out_dir / "lib/native").exists())
            self.assertFalse((tmp / "escape.txt").exists())

    def test_resolve_uos_deb_and_uosserver_metadata(self) -> None:
        sample_api = {
            "_embedded": {
                "firmware": [
                    {
                        "product": "unifi",
                        "platform": "uos-deb11-amd64",
                        "version": "v10.6.109-36013-1",
                        "file_size": 153062814,
                        "sha256_checksum": "a" * 64,
                        "_links": {"data": {"href": "https://fw-download.ubnt.com/data/unifi/10.deb"}},
                    },
                    {
                        "product": "unifi",
                        "platform": "uos-deb13-amd64",
                        "version": "v11.1.61-38169-1",
                        "file_size": 158918840,
                        "sha256_checksum": "b" * 64,
                        "_links": {"data": {"href": "https://fw-download.ubnt.com/data/unifi/11.deb"}},
                    },
                ]
            }
        }
        rel = rex.resolve_uos_deb_release(sample_api, arch="amd64")
        self.assertEqual(rel["version"], "11.1.61")
        self.assertEqual(rel["upstream_version"], "v11.1.61-38169-1")
        self.assertEqual(rel["url"], "https://fw-download.ubnt.com/data/unifi/11.deb")

        html = (
            'href="https://fw-download.ubnt.com/data/unifi-os-server/'
            'e092-linux-x64-6.0.24-505c8a4f-4ea0-58f5-8d6b-51c934151388.24-x64"'
        )
        uos = rex.resolve_uosserver_release(html, arch="amd64")
        self.assertEqual(uos["version"], "6.0.24")
        self.assertIn("6.0.24", uos["url"])

    def test_convert_fat_ace_jar_to_standalone_thin_layout(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            unifi_dir = pathlib.Path(td)
            lib_dir = unifi_dir / "lib"
            lib_dir.mkdir(parents=True)
            fat_ace = lib_dir / "ace.jar"

            with zipfile.ZipFile(fat_ace, mode="w") as zf:
                zf.writestr(
                    "META-INF/MANIFEST.MF",
                    "Manifest-Version: 1.0\r\nMain-Class: org.springframework.boot.loader.launch.JarLauncher\r\n"
                    "Start-Class: com.ubnt.ace.BootLauncher\r\n\r\n",
                )
                zf.writestr("BOOT-INF/classes/com/ubnt/ace/Launcher.class", b"\xca\xfe\xba\xbeLAUNCHER")
                zf.writestr("BOOT-INF/classes/system.properties", b"version=11.1.61\n")
                zf.writestr(
                    "BOOT-INF/classpath.idx",
                    '- "BOOT-INF/lib/tomcat-embed-core-10.1.59.jar"\n'
                    '- "BOOT-INF/lib/internal-dependencies.jar"\n',
                )
                zf.writestr("BOOT-INF/lib/tomcat-embed-core-10.1.59.jar", b"PK_TOMCAT_JAR")
                zf.writestr("BOOT-INF/lib/internal-dependencies.jar", b"PK_INTERNAL_JAR")
                zf.writestr("org/springframework/boot/loader/launch/JarLauncher.class", b"LOADER")

            rex.convert_fat_ace_jar_to_standalone(unifi_dir)

            self.assertEqual((lib_dir / "local/tomcat-embed-core-10.1.59.jar").read_bytes(), b"PK_TOMCAT_JAR")
            self.assertEqual((lib_dir / "local/internal-dependencies.jar").read_bytes(), b"PK_INTERNAL_JAR")

            with zipfile.ZipFile(fat_ace, mode="r") as thin:
                names = set(thin.namelist())
                self.assertIn("com/ubnt/ace/Launcher.class", names)
                self.assertIn("system.properties", names)
                self.assertFalse(any(n.startswith("BOOT-INF/") for n in names))
                raw_mf = thin.read("META-INF/MANIFEST.MF").decode("utf-8")

            for raw_line in raw_mf.split("\r\n"):
                self.assertLessEqual(len(raw_line.encode("utf-8")), 72)

            unfolded = raw_mf.replace("\r\n ", "")
            self.assertIn("Main-Class: com.ubnt.ace.Launcher\r\n", unfolded)
            self.assertIn(
                "Class-Path: ace.jar ./local/internal-dependencies.jar ./local/tomcat-embed-core-10.1.59.jar\r\n",
                unfolded,
            )


if __name__ == "__main__":
    unittest.main()
