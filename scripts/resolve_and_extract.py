#!/usr/bin/env python3
"""Resolve, verify, and extract UniFi Network 11+ from Ubiquiti UOS artifacts."""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import pathlib
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import threading
import urllib.request
import zipfile
from typing import Any

FW_API_UNIFI_URL = (
    "https://fw-update.ui.com/api/firmware-latest"
    "?filter=eq~~product~~unifi&filter=eq~~channel~~release"
)
UI_DOWNLOAD_URL = "https://ui.com/download"
USER_AGENT = (
    "Mozilla/5.0 (X11; FreeBSD amd64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

_SEMVER_RE = re.compile(r"v?(\d+)\.(\d+)\.(\d+)")
_UOSSERVER_URL_RE = re.compile(
    r"https://fw-download\.ubnt\.com/data/unifi-os-server/"
    r"[0-9a-f]+-linux-(x64|arm64)-(\d+\.\d+\.\d+)-[0-9a-f-]+\.\d+-(?:x64|arm64)"
)
_UNIFI_PREFIX = "usr/lib/unifi/"


def _semver_tuple(ver_str: str) -> tuple[int, int, int]:
    m = _SEMVER_RE.search(ver_str)
    if not m:
        return (0, 0, 0)
    return (int(m.group(1)), int(m.group(2)), int(m.group(3)))


def _clean_version(ver_str: str) -> str:
    m = _SEMVER_RE.search(ver_str)
    if not m:
        raise ValueError(f"Cannot parse semantic version from {ver_str!r}")
    return f"{m.group(1)}.{m.group(2)}.{m.group(3)}"


def verify_sha256(path: pathlib.Path, expected_sha256: str) -> str:
    """Compute SHA256 of path and raise ValueError if it does not match expected_sha256."""
    h = hashlib.sha256()
    with pathlib.Path(path).open("rb") as fh:
        while True:
            chunk = fh.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    digest = h.hexdigest()
    if expected_sha256 and digest.lower() != expected_sha256.strip().lower():
        raise ValueError(
            f"SHA256 mismatch for {path}: got {digest}, expected {expected_sha256}"
        )
    return digest


def _is_excluded_relpath(rel_posix: str) -> bool:
    if not rel_posix or rel_posix == ".":
        return True
    if rel_posix == "lib/native" or rel_posix.startswith("lib/native/"):
        return True
    if rel_posix == "bin/mongod":
        return True
    return False


def _resolve_safe_dest(root_resolved: pathlib.Path, rel_posix: str) -> pathlib.Path | None:
    parts = pathlib.PurePosixPath(rel_posix).parts
    if any(p in ("..", "") for p in parts):
        return None
    candidate = (root_resolved / pathlib.Path(*parts)).resolve()
    try:
        candidate.relative_to(root_resolved)
    except ValueError:
        return None
    if candidate == root_resolved:
        return None
    return candidate


def _extract_tar_member_into_unifi(
    tf: tarfile.TarFile,
    member: tarfile.TarInfo,
    root_resolved: pathlib.Path,
    *,
    apply_whiteouts: bool,
) -> None:
    norm = member.name.lstrip("./")
    if norm == "usr/lib/unifi":
        return
    if not norm.startswith(_UNIFI_PREFIX):
        return

    # Reject raw traversal segments before PurePosixPath collapses them
    raw_rel = norm[len(_UNIFI_PREFIX):]
    raw_segments = [seg for seg in raw_rel.split("/") if seg and seg != "."]
    if ".." in raw_segments or not raw_segments:
        return

    rel_posix = "/".join(raw_segments)
    basename = raw_segments[-1]
    parent_rel = "/".join(raw_segments[:-1])

    if apply_whiteouts and basename == ".wh..wh..opq":
        target_dir = (
            root_resolved
            if not parent_rel
            else _resolve_safe_dest(root_resolved, parent_rel)
        )
        if target_dir is not None and target_dir.is_dir():
            for child in list(target_dir.iterdir()):
                if child.is_dir() and not child.is_symlink():
                    shutil.rmtree(child)
                else:
                    child.unlink(missing_ok=True)
        return

    if apply_whiteouts and basename.startswith(".wh."):
        wh_target_rel = (
            f"{parent_rel}/{basename[4:]}" if parent_rel else basename[4:]
        )
        target = _resolve_safe_dest(root_resolved, wh_target_rel)
        if target is not None:
            if target.is_dir() and not target.is_symlink():
                shutil.rmtree(target)
            elif target.exists() or target.is_symlink():
                target.unlink()
        return

    if _is_excluded_relpath(rel_posix):
        return

    dest = _resolve_safe_dest(root_resolved, rel_posix)
    if dest is None:
        return

    if member.isdir():
        dest.mkdir(parents=True, exist_ok=True)
        os.chmod(dest, 0o755)
    elif member.isfile():
        dest.parent.mkdir(parents=True, exist_ok=True)
        if dest.exists() or dest.is_symlink():
            if dest.is_dir() and not dest.is_symlink():
                shutil.rmtree(dest)
            else:
                dest.unlink()
        src_stream = tf.extractfile(member)
        if src_stream is None:
            return
        with src_stream, dest.open("wb") as out_fh:
            shutil.copyfileobj(src_stream, out_fh, length=512 * 1024)
        is_exec = rel_posix.startswith("bin/") or bool(member.mode & stat.S_IXUSR)
        os.chmod(dest, 0o755 if is_exec else 0o644)
    elif member.issym():
        link_target = member.linkname
        if not link_target.startswith("/") and ".." not in link_target.split("/"):
            dest.parent.mkdir(parents=True, exist_ok=True)
            if dest.exists() or dest.is_symlink():
                dest.unlink()
            os.symlink(link_target, dest)


class _BoundedFileSlice(io.RawIOBase):
    """Read-only view over a byte range of an open binary file without copying into RAM."""

    def __init__(self, fh: io.BufferedReader, start: int, length: int) -> None:
        self._fh = fh
        self._start = start
        self._length = length
        self._pos = 0

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self._pos

    def seek(self, offset: int, whence: int = io.SEEK_SET) -> int:
        if whence == io.SEEK_SET:
            new_pos = offset
        elif whence == io.SEEK_CUR:
            new_pos = self._pos + offset
        elif whence == io.SEEK_END:
            new_pos = self._length + offset
        else:
            raise ValueError(f"Invalid whence: {whence}")
        self._pos = max(0, min(self._length, new_pos))
        return self._pos

    def readinto(self, b: Any) -> int:
        remaining = self._length - self._pos
        if remaining <= 0:
            return 0
        mv = memoryview(b)
        chunk_len = min(len(mv), remaining)
        self._fh.seek(self._start + self._pos)
        data = self._fh.read(chunk_len)
        n = len(data)
        mv[:n] = data
        self._pos += n
        return n


def _wrap_manifest_header(header: str, value: str) -> str:
    raw = f"{header}: {value}".encode("utf-8")
    if len(raw) <= 72:
        return raw.decode("utf-8") + "\r\n"
    chunks = [raw[:72].decode("utf-8")]
    pos = 72
    while pos < len(raw):
        chunks.append(" " + raw[pos : pos + 71].decode("utf-8"))
        pos += 71
    return "\r\n".join(chunks) + "\r\n"


def convert_fat_ace_jar_to_standalone(unifi_dir: pathlib.Path) -> bool:
    """Explode a Spring Boot UOS fat lib/ace.jar into a standalone thin ace.jar + lib/local/*.jar."""
    ace_path = pathlib.Path(unifi_dir) / "lib/ace.jar"
    if not ace_path.is_file() or not zipfile.is_zipfile(ace_path):
        return False

    with zipfile.ZipFile(ace_path, mode="r") as zf:
        all_names = zf.namelist()
        if not any(n.startswith("BOOT-INF/") for n in all_names):
            return False

        all_lib_entries = [
            n for n in all_names if n.startswith("BOOT-INF/lib/") and n.endswith(".jar")
        ]
        lib_set = set(all_lib_entries)

        ordered_libs: list[str] = []
        if "BOOT-INF/classpath.idx" in lib_set or "BOOT-INF/classpath.idx" in all_names:
            idx_text = zf.read("BOOT-INF/classpath.idx").decode("utf-8", "replace")
            for m in re.finditer(r'"(BOOT-INF/lib/[^"]+\.jar)"', idx_text):
                cand = m.group(1)
                if cand in lib_set and cand not in ordered_libs:
                    ordered_libs.append(cand)

        for entry in all_lib_entries:
            if entry not in ordered_libs:
                ordered_libs.append(entry)

        # Prioritize internal-dependencies.jar at the front of Class-Path (matching unifi10)
        internal_entry = "BOOT-INF/lib/internal-dependencies.jar"
        if internal_entry in ordered_libs:
            ordered_libs.remove(internal_entry)
            ordered_libs.insert(0, internal_entry)

        local_dir = pathlib.Path(unifi_dir) / "lib/local"
        local_dir.mkdir(parents=True, exist_ok=True)

        cp_tokens = ["ace.jar"]
        for entry in ordered_libs:
            jar_name = entry.rsplit("/", 1)[-1]
            if jar_name.startswith("spring-boot-jarmode-tools"):
                continue
            target_jar = local_dir / jar_name
            with zf.open(entry, mode="r") as src, target_jar.open("wb") as dst:
                shutil.copyfileobj(src, dst, length=512 * 1024)
            os.chmod(target_jar, 0o644)
            cp_tokens.append(f"./local/{jar_name}")

        manifest_text = (
            _wrap_manifest_header("Manifest-Version", "1.0")
            + _wrap_manifest_header("Implementation-Vendor", "Ubiquiti Networks")
            + _wrap_manifest_header("Implementation-Title", "UniFi")
            + _wrap_manifest_header("Main-Class", "com.ubnt.ace.Launcher")
            + _wrap_manifest_header("Class-Path", " ".join(cp_tokens))
            + "\r\n"
        )

        tmp_thin = ace_path.with_name(f".ace.jar.thin.{os.getpid()}")
        try:
            # ZIP_STORED avoids re-compressing small class files: builds ~10x faster
            # and allows direct mmap classloading on JVM startup.
            with zipfile.ZipFile(tmp_thin, mode="w", compression=zipfile.ZIP_STORED) as out_zf:
                out_zf.writestr("META-INF/MANIFEST.MF", manifest_text.encode("utf-8"))
                for name in all_names:
                    if name.startswith("BOOT-INF/classes/"):
                        rel = name[len("BOOT-INF/classes/") :]
                        if not rel or rel.endswith("/"):
                            continue
                        out_zf.writestr(rel, zf.read(name))
                    elif (
                        name.startswith("META-INF/")
                        and name != "META-INF/MANIFEST.MF"
                        and not name.endswith(("/", ".SF", ".DSA", ".RSA"))
                    ):
                        out_zf.writestr(name, zf.read(name))
            os.chmod(tmp_thin, 0o644)
            os.replace(tmp_thin, ace_path)
        except BaseException:
            tmp_thin.unlink(missing_ok=True)
            raise

    return True


def _extract_tar_stream_fast(
    deb_path: pathlib.Path,
    payload_start: int,
    payload_size: int,
    member_name: str,
    root_resolved: pathlib.Path,
) -> bool:
    """Use multi-threaded native xz/zstd/gzip decompression when available for fast extraction."""
    cmd: list[str] | None = None
    if member_name.endswith(".xz") and shutil.which("xz"):
        cmd = ["xz", "-T0", "-dc"]
    elif member_name.endswith(".zst") and shutil.which("zstd"):
        cmd = ["zstd", "-dc", "-T0"]
    elif member_name.endswith(".gz") and shutil.which("gzip"):
        cmd = ["gzip", "-dc"]

    if not cmd:
        return False

    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    assert proc.stdin is not None and proc.stdout is not None
    feed_err: list[BaseException] = []

    def _feeder() -> None:
        try:
            with deb_path.open("rb") as src:
                src.seek(payload_start)
                remaining = payload_size
                while remaining > 0:
                    chunk = src.read(min(1024 * 1024, remaining))
                    if not chunk:
                        break
                    proc.stdin.write(chunk)
                    remaining -= len(chunk)
        except BrokenPipeError:
            pass
        except BaseException as exc:
            feed_err.append(exc)
        finally:
            try:
                proc.stdin.close()
            except OSError:
                pass

    feeder = threading.Thread(target=_feeder, daemon=True)
    feeder.start()
    try:
        with tarfile.open(fileobj=proc.stdout, mode="r|") as tf:
            for member in tf:
                _extract_tar_member_into_unifi(
                    tf, member, root_resolved, apply_whiteouts=False
                )
    finally:
        proc.stdout.close()
        feeder.join(timeout=30)
        rc = proc.wait(timeout=30)

    if feed_err or rc != 0:
        return False
    return True


def extract_unifi_from_deb(deb_path: pathlib.Path, out_dir: pathlib.Path) -> pathlib.Path:
    """Extract usr/lib/unifi from a Debian .deb archive in pure Python without dpkg/binutils."""
    deb_path = pathlib.Path(deb_path)
    out_dir = pathlib.Path(out_dir)
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    root_resolved = out_dir.resolve()

    found_data_tar = False
    with deb_path.open("rb") as fh:
        magic = fh.read(8)
        if magic != b"!<arch>\n":
            raise ValueError(f"{deb_path} is not a valid Unix ar (.deb) archive")

        offset = 8
        file_size = deb_path.stat().st_size
        while offset + 60 <= file_size:
            fh.seek(offset)
            hdr = fh.read(60)
            if len(hdr) < 60:
                break
            if hdr[58:60] != b"`\n":
                raise ValueError(f"Corrupt ar member header at offset {offset} in {deb_path}")
            raw_name = hdr[0:16].decode("ascii", "replace").strip()
            name = raw_name.rstrip("/")
            size = int(hdr[48:58].decode("ascii").strip())
            payload_start = offset + 60

            if name.startswith("data.tar"):
                found_data_tar = True
                if not _extract_tar_stream_fast(
                    deb_path, payload_start, size, name, root_resolved
                ):
                    if out_dir.exists():
                        shutil.rmtree(out_dir)
                    out_dir.mkdir(parents=True, exist_ok=True)
                    slice_reader = io.BufferedReader(_BoundedFileSlice(fh, payload_start, size))
                    with tarfile.open(fileobj=slice_reader, mode="r:*") as tf:
                        for member in tf:
                            _extract_tar_member_into_unifi(
                                tf, member, root_resolved, apply_whiteouts=False
                            )
                break

            offset = payload_start + size + (size % 2)

    if not found_data_tar:
        raise ValueError(f"{deb_path} did not contain a data.tar.* member")
    if not (out_dir / "lib/ace.jar").is_file():
        raise ValueError(f"Extracted {deb_path}, but lib/ace.jar was missing")
    convert_fat_ace_jar_to_standalone(out_dir)
    return out_dir


def extract_unifi_from_uosserver(
    installer_path: pathlib.Path, out_dir: pathlib.Path
) -> pathlib.Path:
    """Extract usr/lib/unifi from a UniFi OS Server ELF+ZIP installer's embedded OCI layers."""
    installer_path = pathlib.Path(installer_path)
    out_dir = pathlib.Path(out_dir)
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    root_resolved = out_dir.resolve()

    with tempfile.TemporaryDirectory(prefix="os-unifi-oci-") as td:
        tmp_img = pathlib.Path(td) / "image.tar"
        with zipfile.ZipFile(installer_path, mode="r") as zf:
            if "image.tar" not in zf.namelist():
                raise ValueError(f"{installer_path} ZIP payload is missing image.tar")
            with zf.open("image.tar", mode="r") as src, tmp_img.open("wb") as dst:
                shutil.copyfileobj(src, dst, length=1024 * 1024)

        with tarfile.open(tmp_img, mode="r") as outer_tf:
            names = set(outer_tf.getnames())
            layer_paths: list[str] = []
            if "manifest.json" in names:
                m_fh = outer_tf.extractfile("manifest.json")
                assert m_fh is not None
                manifest_list = json.loads(m_fh.read().decode("utf-8"))
                layer_paths = list(manifest_list[0]["Layers"])
            elif "index.json" in names:
                idx_fh = outer_tf.extractfile("index.json")
                assert idx_fh is not None
                idx = json.loads(idx_fh.read().decode("utf-8"))
                digest = idx["manifests"][0]["digest"].replace("sha256:", "")
                mf_fh = outer_tf.extractfile(f"blobs/sha256/{digest}")
                assert mf_fh is not None
                mf = json.loads(mf_fh.read().decode("utf-8"))
                layer_paths = [
                    f"blobs/sha256/{layer['digest'].replace('sha256:', '')}"
                    for layer in mf["layers"]
                ]
            else:
                raise ValueError("image.tar contains neither manifest.json nor index.json")

            for layer_member_name in layer_paths:
                layer_stream = outer_tf.extractfile(layer_member_name)
                if layer_stream is None:
                    raise ValueError(f"Missing layer blob {layer_member_name} in image.tar")
                with layer_stream, tarfile.open(fileobj=layer_stream, mode="r:*") as layer_tf:
                    for member in layer_tf:
                        _extract_tar_member_into_unifi(
                            layer_tf, member, root_resolved, apply_whiteouts=True
                        )

    if not (out_dir / "lib/ace.jar").is_file():
        raise ValueError(f"Extracted {installer_path}, but lib/ace.jar was missing")
    convert_fat_ace_jar_to_standalone(out_dir)
    return out_dir


def _detect_unifi_swai_and_version(unifi_dir: pathlib.Path, fallback_version: str = "") -> tuple[str | None, str]:
    react_js = unifi_dir / "webapps/ROOT/app-unifi/react/js"
    swai_name: str | None = None
    if react_js.is_dir():
        matches = sorted(react_js.glob("swai.*.js"))
        if matches:
            swai_name = matches[0].name

    ver = fallback_version
    manifest = unifi_dir / "webapps/ROOT/app-unifi/manifest.json"
    if manifest.is_file():
        try:
            raw = str(json.loads(manifest.read_text(encoding="utf-8", errors="ignore")).get("version", ""))
            m = _SEMVER_RE.search(raw)
            if m:
                ver = f"{m.group(1)}.{m.group(2)}.{m.group(3)}"
        except Exception:
            pass
    return swai_name, ver or "11.0.0"


def _should_keep_login_angular_rel(rel: str) -> bool:
    if not rel or rel == ".":
        return False
    if rel.startswith((
        "images/devices/",
        "images/dpi/",
        "images/clients/",
        "images/modules/",
        "images/dashboard/",
        "images/whatsNew/",
        "images/flags/",
    )):
        return False
    if rel.startswith("js/dynamic.") and rel != "js/dynamic.settings.js":
        return False
    if (
        rel.startswith("locales/")
        and not rel.startswith("locales/en/")
        and not rel.endswith(("/account.json", "/common.json", "/apiMessages.json", "/errors.json"))
    ):
        return False
    return True


def overlay_official_login_ui(
    login_deb_path: pathlib.Path,
    unifi_dir: pathlib.Path,
    *,
    unifi_version: str = "",
) -> bool:
    """Overlay Ubiquiti's official standalone Angular login UI from 10.6.x onto UniFi 11+ webapps.

    Ubiquiti removed the legacy standalone login assets from uos-deb13 (causing /manage/account/login
    to load swai.js -> /v2/api/info 401 -> infinite reload loop). Extracting only Ubiquiti's own
    angular/<hash> login bundle and wiring its swai chunk pointer to the UniFi 11+ React bundle
    restores the official UniFi Network sign-in screen without redistributing any Ubiquiti files.
    """
    login_deb_path = pathlib.Path(login_deb_path)
    unifi_dir = pathlib.Path(unifi_dir)
    app_unifi_dir = unifi_dir / "webapps/ROOT/app-unifi"
    if not login_deb_path.is_file() or not app_unifi_dir.is_dir():
        return False

    swai_11, target_ver = _detect_unifi_swai_and_version(unifi_dir, fallback_version=unifi_version)
    angular_prefix = "usr/lib/unifi/webapps/ROOT/app-unifi/angular/"
    extracted_hash: str | None = None
    app_unifi_resolved = app_unifi_dir.resolve()

    def _consume_tar(tf: tarfile.TarFile) -> None:
        nonlocal extracted_hash
        for member in tf:
            norm = member.name.lstrip("./")
            if not norm.startswith(angular_prefix) or not member.isfile():
                continue
            sub = norm[len(angular_prefix):]
            parts = [seg for seg in sub.split("/") if seg and seg != "."]
            if len(parts) < 2 or ".." in parts:
                continue
            ang_hash = parts[0]
            rel = "/".join(parts[1:])
            if not _should_keep_login_angular_rel(rel):
                continue
            dest = _resolve_safe_dest(app_unifi_resolved, f"angular/{ang_hash}/{rel}")
            if dest is None:
                continue
            src = tf.extractfile(member)
            if src is None:
                continue
            data = src.read()
            if rel == "js/index.js":
                txt = data.decode("utf-8", "replace")
                if swai_11:
                    txt = re.sub(r'swai:\["[a-zA-Z0-9._-]+\.js"\]', f'swai:["{swai_11}"]', txt)
                txt = re.sub(r'VERSION:"[^"]+"', f'VERSION:"{target_ver}.0"', txt)
                data = txt.encode("utf-8")
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
            os.chmod(dest, 0o644)
            extracted_hash = ang_hash

    found_data_tar = False
    with login_deb_path.open("rb") as fh:
        if fh.read(8) != b"!<arch>\n":
            raise ValueError(f"{login_deb_path} is not a valid Unix ar (.deb) archive")
        offset = 8
        file_size = login_deb_path.stat().st_size
        while offset + 60 <= file_size:
            fh.seek(offset)
            hdr = fh.read(60)
            if len(hdr) < 60:
                break
            name = hdr[0:16].decode("ascii", "replace").strip().rstrip("/")
            size = int(hdr[48:58].decode("ascii").strip())
            payload_start = offset + 60
            if name.startswith("data.tar"):
                found_data_tar = True
                cmd: list[str] | None = None
                if name.endswith(".xz") and shutil.which("xz"):
                    cmd = ["xz", "-T0", "-dc"]
                elif name.endswith(".zst") and shutil.which("zstd"):
                    cmd = ["zstd", "-dc", "-T0"]
                elif name.endswith(".gz") and shutil.which("gzip"):
                    cmd = ["gzip", "-dc"]

                used_fast = False
                if cmd:
                    proc = subprocess.Popen(
                        cmd,
                        stdin=subprocess.PIPE,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.DEVNULL,
                    )
                    assert proc.stdin is not None and proc.stdout is not None

                    def _feed_login() -> None:
                        try:
                            with login_deb_path.open("rb") as src_fh:
                                src_fh.seek(payload_start)
                                rem = size
                                while rem > 0:
                                    chunk = src_fh.read(min(1024 * 1024, rem))
                                    if not chunk:
                                        break
                                    proc.stdin.write(chunk)
                                    rem -= len(chunk)
                        except OSError:
                            pass
                        finally:
                            try:
                                proc.stdin.close()
                            except OSError:
                                pass

                    feeder = threading.Thread(target=_feed_login, daemon=True)
                    feeder.start()
                    try:
                        with tarfile.open(fileobj=proc.stdout, mode="r|") as tf:
                            _consume_tar(tf)
                    finally:
                        proc.stdout.close()
                        feeder.join(timeout=30)
                        used_fast = proc.wait(timeout=30) == 0

                if not used_fast:
                    slice_reader = io.BufferedReader(_BoundedFileSlice(fh, payload_start, size))
                    with tarfile.open(fileobj=slice_reader, mode="r:*") as tf:
                        _consume_tar(tf)
                break
            offset = payload_start + size + (size % 2)

    if not found_data_tar or not extracted_hash:
        return False

    login_html = app_unifi_dir / "login-ui.html"
    login_html.write_text(
        '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>UniFi Network</title>'
        '<meta name="viewport" content="width=device-width, initial-scale=1, shrink-to-fit=no" unifi-prevent-focus-zoom>'
        '<meta name="apple-itunes-app" content="app-id=1057750338"><base href="/manage/">'
        f'<link rel="icon" href="angular/{extracted_hash}/images/favicons/favicon-32.png?v=2" sizes="32x32">'
        f'<link rel="icon" href="angular/{extracted_hash}/images/favicons/favicon-16.png?v=2" sizes="16x16">'
        f'<script src="angular/{extracted_hash}/js/index.js" defer></script>'
        '</head><body><div id="unifi-network-app-container"></div></body></html>\n',
        encoding="utf-8",
    )
    os.chmod(login_html, 0o644)

    urlrewrite = unifi_dir / "webapps/ROOT/WEB-INF/urlrewrite.xml"
    if urlrewrite.is_file():
        txt = urlrewrite.read_text(encoding="utf-8")
        if "/app-unifi/login-ui.html" not in txt:
            rule = (
                "    <rule>\n"
                "        <from>^/manage/(account/(login|verify)|sso_login|oauth).*$</from>\n"
                "        <set type=\"response-header\" name=\"X-Frame-Options\">SAMEORIGIN</set>\n"
                "        <to last=\"true\">/app-unifi/login-ui.html</to>\n"
                "    </rule>\n"
            )
            anchor = "    <rule>\n        <from>^/manage/.*$</from>"
            if anchor in txt:
                txt = txt.replace(anchor, rule + anchor, 1)
            else:
                txt = txt.replace("</urlrewrite>", rule + "</urlrewrite>", 1)
            urlrewrite.write_text(txt, encoding="utf-8")

    return True


def resolve_uos_deb_release(api_json: dict[str, Any], arch: str = "amd64") -> dict[str, Any]:
    """Select the newest UniFi OS Network .deb release for arch from fw-update.ui.com JSON."""
    fws = api_json.get("_embedded", {}).get("firmware", [])
    matches = [
        fw
        for fw in fws
        if fw.get("product") == "unifi"
        and str(fw.get("platform", "")).endswith(f"-{arch}")
    ]
    if not matches:
        raise LookupError(f"No product=unifi firmware entry found for arch={arch!r}")
    best = max(matches, key=lambda fw: _semver_tuple(str(fw.get("version", ""))))
    upstream_ver = str(best["version"])
    return {
        "version": _clean_version(upstream_ver),
        "upstream_version": upstream_ver,
        "source": "uos-deb13",
        "arch": arch,
        "platform": str(best["platform"]),
        "url": str(best["_links"]["data"]["href"]),
        "sha256": str(best["sha256_checksum"]),
        "size": int(best["file_size"]),
    }


def resolve_uosserver_release(html: str, arch: str = "amd64") -> dict[str, Any]:
    """Extract the newest Linux UniFi OS Server installer URL for arch from ui.com/download."""
    want_raw = "x64" if arch == "amd64" else "arm64"
    candidates: list[tuple[tuple[int, int, int], str, str]] = []
    for m in _UOSSERVER_URL_RE.finditer(html):
        raw_arch, ver = m.group(1), m.group(2)
        if raw_arch == want_raw:
            candidates.append((_semver_tuple(ver), ver, m.group(0)))
    if not candidates:
        raise LookupError(f"No UniFi OS Server Linux release found for arch={arch!r}")
    _, best_ver, best_url = max(candidates, key=lambda item: item[0])
    return {
        "version": best_ver,
        "source": "uosserver",
        "arch": arch,
        "url": best_url,
    }


def _http_get_bytes(url: str, timeout: float = 30.0) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def download_artifact(
    url: str,
    dest: pathlib.Path,
    *,
    expected_sha256: str = "",
    expected_size: int | None = None,
) -> pathlib.Path:
    """Download artifact atomically, reusing cached file if SHA256 matches."""
    dest = pathlib.Path(dest)
    if dest.is_file() and dest.stat().st_size > 0:
        try:
            if not expected_sha256 or verify_sha256(dest, expected_sha256):
                return dest
        except ValueError:
            dest.unlink(missing_ok=True)

    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_name(f".{dest.name}.part.{os.getpid()}")
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=180) as resp, part.open("wb") as out:
            total = 0
            while True:
                chunk = resp.read(1024 * 1024)
                if not chunk:
                    break
                out.write(chunk)
                total += len(chunk)
            if expected_size is not None and total != expected_size:
                raise IOError(f"Incomplete download: got {total} bytes, expected {expected_size}")
        if expected_sha256:
            verify_sha256(part, expected_sha256)
        os.replace(part, dest)
    except BaseException:
        part.unlink(missing_ok=True)
        raise
    return dest


def _cached_filename(info: dict[str, Any]) -> str:
    url_tail = str(info["url"]).rsplit("/", 1)[-1]
    return url_tail or f"unifi-{info['version']}.bin"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_ver = sub.add_parser("print-version")
    p_ver.add_argument("--distinfo", default="distinfo.json")

    p_fetch = sub.add_parser("fetch")
    p_fetch.add_argument("--distinfo", default="distinfo.json")
    p_fetch.add_argument("--cache-dir", default="cache")

    p_ext = sub.add_parser("extract")
    p_ext.add_argument("--distinfo", default="distinfo.json")
    p_ext.add_argument("--cache-dir", default="cache")
    p_ext.add_argument("--out-dir", default="build/unifi")
    p_ext.add_argument("--installer", default="", help="Optional local uosserver ELF+ZIP binary")

    p_upd = sub.add_parser("update-distinfo")
    p_upd.add_argument("--distinfo", default="distinfo.json")
    p_upd.add_argument("--arch", default="amd64", choices=("amd64", "arm64"))

    args = parser.parse_args(argv)
    distinfo_path = pathlib.Path(args.distinfo)

    if args.cmd == "print-version":
        info = json.loads(distinfo_path.read_text(encoding="utf-8"))
        print(info["version"])
        return 0

    if args.cmd == "update-distinfo":
        prev_info: dict[str, Any] = {}
        if distinfo_path.is_file():
            try:
                prev_info = json.loads(distinfo_path.read_text(encoding="utf-8"))
            except Exception:
                prev_info = {}
        api_data = json.loads(_http_get_bytes(FW_API_UNIFI_URL).decode("utf-8"))
        info = resolve_uos_deb_release(api_data, arch=args.arch)
        try:
            html = _http_get_bytes(UI_DOWNLOAD_URL).decode("utf-8", "replace")
            uos = resolve_uosserver_release(html, arch=args.arch)
            info["uosserver_fallback"] = {"version": uos["version"], "url": uos["url"]}
        except Exception:
            if "uosserver_fallback" in prev_info:
                info["uosserver_fallback"] = prev_info["uosserver_fallback"]
        if "login_ui_source" in prev_info:
            info["login_ui_source"] = prev_info["login_ui_source"]
        distinfo_path.write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
        print(f"Updated {distinfo_path} -> UniFi {info['version']} ({info['sha256'][:12]}...)")
        return 0

    info = json.loads(distinfo_path.read_text(encoding="utf-8"))
    cache_dir = pathlib.Path(args.cache_dir)
    artifact_path = cache_dir / _cached_filename(info)

    if args.cmd == "fetch":
        print(f"Fetching UniFi {info['version']} ({info['source']})...")
        download_artifact(
            info["url"],
            artifact_path,
            expected_sha256=info.get("sha256", ""),
            expected_size=info.get("size"),
        )
        print(f"Verified {artifact_path}")
        return 0

    if args.cmd == "extract":
        out_dir = pathlib.Path(args.out_dir)
        if args.installer:
            inst = pathlib.Path(args.installer)
            print(f"Extracting UniFi runtime from uosserver installer {inst}...")
            extract_unifi_from_uosserver(inst, out_dir)
        elif info.get("source") == "uosserver":
            download_artifact(
                info["url"],
                artifact_path,
                expected_sha256=info.get("sha256", ""),
                expected_size=info.get("size"),
            )
            extract_unifi_from_uosserver(artifact_path, out_dir)
        else:
            download_artifact(
                info["url"],
                artifact_path,
                expected_sha256=info.get("sha256", ""),
                expected_size=info.get("size"),
            )
            print(f"Extracting UniFi {info['version']} from {artifact_path.name}...")
            extract_unifi_from_deb(artifact_path, out_dir)

        login_src = info.get("login_ui_source")
        if isinstance(login_src, dict) and login_src.get("url"):
            login_ver = str(login_src.get("version", "10.6.111"))
            login_cache = cache_dir / f"unifi-login-ui-{login_ver}.deb"
            print(f"Overlaying official Ubiquiti login UI ({login_ver})...")
            download_artifact(
                str(login_src["url"]),
                login_cache,
                expected_sha256=str(login_src.get("sha256", "")),
                expected_size=login_src.get("size"),
            )
            overlay_official_login_ui(login_cache, out_dir, unifi_version=str(info["version"]))

        print(f"Extracted UniFi runtime to {out_dir}")
        return 0

    return 1


if __name__ == "__main__":
    sys.exit(main())
