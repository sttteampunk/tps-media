#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST_SCRIPT="$DIR/tps-zen-host.py"
VERIFY_SCRIPT="$DIR/verify-xpi.py"
XPI_FILE="$DIR/tps-zen-bridge-1.0.0.xpi"
MANIFEST_DIR="$HOME/.mozilla/native-messaging-hosts"
MANIFEST_FILE="$MANIFEST_DIR/sttteampunk.tps_zen.json"

python3 "$VERIFY_SCRIPT"

chmod +x "$HOST_SCRIPT"
mkdir -p "$MANIFEST_DIR"

python3 - "$HOST_SCRIPT" "$MANIFEST_FILE" <<'PY'
import json, os, sys, tempfile

host_script, manifest_file = sys.argv[1], sys.argv[2]
manifest_dir = os.path.dirname(manifest_file)

if os.path.islink(manifest_file):
    raise SystemExit(f"Refusing to overwrite symlink: {manifest_file}")

payload = {
    "name": "sttteampunk.tps_zen",
    "description": "TP-S per-tab MPRIS bridge for Zen Browser",
    "path": host_script,
    "type": "stdio",
    "allowed_extensions": [
        "tps-zen-bridge@sttteampunk.dev",
    ],
}

fd, tmp_path = tempfile.mkstemp(prefix=".tps-zen-manifest-", dir=manifest_dir)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)
        f.write("\n")
    os.chmod(tmp_path, 0o644)
    os.replace(tmp_path, manifest_file)
except Exception:
    try:
        os.unlink(tmp_path)
    except OSError:
        pass
    raise
PY

echo "Installed native messaging manifest: $MANIFEST_FILE"
echo "Host script: $HOST_SCRIPT"
echo "Verified extension: $XPI_FILE"
echo "Drag and drop the verified .xpi above into Zen's about:addons page."
