#!/usr/bin/env python3
"""Verify integrity and source-to-binary parity for zen-bridge/tps-zen-bridge-1.0.0.xpi."""

import base64
import hashlib
import pathlib
import stat
import sys
import zipfile

EXPECTED_XPI_NAME = "tps-zen-bridge-1.0.0.xpi"
EXPECTED_XPI_SHA256 = "788d826296fc4125a3a4e666f07667071a73b9063ba908eacff3d74404cdfa9d"

EXPECTED_SOURCE_FILES = frozenset({
    "background.js",
    "content.js",
    "manifest.json",
})

EXPECTED_META_FILES = frozenset({
    "META-INF/cose.manifest",
    "META-INF/cose.sig",
    "META-INF/manifest.mf",
    "META-INF/mozilla.sf",
    "META-INF/mozilla.rsa",
})


def parse_manifest_sha256(raw_bytes):
    text = raw_bytes.decode("utf-8")
    unfolded = []
    for line in text.splitlines():
        if line.startswith(" ") and unfolded:
            unfolded[-1] += line[1:]
        else:
            unfolded.append(line)

    digests = {}
    cur_name = None
    for line in unfolded:
        if not line.strip():
            cur_name = None
            continue
        if ":" not in line:
            continue
        key, val = line.split(":", 1)
        key_l = key.strip().lower()
        val_s = val.strip()
        if key_l == "name":
            cur_name = val_s
        elif cur_name and key_l in ("sha256-digest", "sha-256-digest"):
            digests[cur_name] = val_s
    return digests


def fail(msg):
    sys.stderr.write(f"ERROR: {msg}\n")
    sys.exit(1)


def main():
    bridge_dir = pathlib.Path(__file__).resolve().parent
    xpi_path = bridge_dir / EXPECTED_XPI_NAME
    ext_dir = bridge_dir / "extension"

    if xpi_path.is_symlink() or not xpi_path.is_file():
        fail(f"missing or non-regular XPI: {xpi_path}")
    if ext_dir.is_symlink() or not ext_dir.is_dir():
        fail(f"missing extension source directory: {ext_dir}")

    xpi_bytes = xpi_path.read_bytes()
    actual_sha256 = hashlib.sha256(xpi_bytes).hexdigest()
    if actual_sha256 != EXPECTED_XPI_SHA256:
        fail(f"XPI SHA-256 mismatch: expected {EXPECTED_XPI_SHA256}, got {actual_sha256}")

    # Ensure extension/ contains no unexpected or symlinked files.
    disk_files = set()
    for p in ext_dir.rglob("*"):
        if p.is_symlink():
            fail(f"symlink disallowed in extension source: {p}")
        if p.is_file():
            disk_files.add(p.relative_to(ext_dir).as_posix())
    if disk_files != EXPECTED_SOURCE_FILES:
        fail(f"extension/ file set mismatch: expected {sorted(EXPECTED_SOURCE_FILES)}, got {sorted(disk_files)}")

    with zipfile.ZipFile(xpi_path, "r") as zf:
        seen = set()
        for info in zf.infolist():
            name = info.filename
            if name in seen:
                fail(f"duplicate ZIP entry: {name}")
            seen.add(name)

            if name.startswith("/") or "\\" in name or ".." in pathlib.PurePosixPath(name).parts:
                fail(f"unsafe ZIP entry path: {name}")

            mode = (info.external_attr >> 16) & 0o170000
            if mode == stat.S_IFLNK:
                fail(f"symlink entry disallowed in XPI: {name}")

        allowed_all = EXPECTED_SOURCE_FILES | EXPECTED_META_FILES
        if seen != allowed_all:
            fail(f"XPI entry set mismatch: expected {sorted(allowed_all)}, got {sorted(seen)}")

        manifest_digests = parse_manifest_sha256(zf.read("META-INF/manifest.mf"))

        for rel in sorted(EXPECTED_SOURCE_FILES):
            zip_data = zf.read(rel)
            disk_data = (ext_dir / rel).read_bytes()
            if zip_data != disk_data:
                fail(f"source-to-XPI byte mismatch for {rel}")

            expected_b64 = base64.b64encode(hashlib.sha256(zip_data).digest()).decode("ascii")
            recorded_b64 = manifest_digests.get(rel)
            if recorded_b64 != expected_b64:
                fail(f"META-INF/manifest.mf SHA-256 mismatch for {rel}")

    print(f"OK: verified {xpi_path}")
    print(f"SHA-256: {actual_sha256}")


if __name__ == "__main__":
    main()
