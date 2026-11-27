#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST_SCRIPT="$DIR/tps-zen-host.py"
MANIFEST_DIR="$HOME/.mozilla/native-messaging-hosts"
MANIFEST_FILE="$MANIFEST_DIR/sttteampunk.tps_zen.json"

chmod +x "$HOST_SCRIPT"
mkdir -p "$MANIFEST_DIR"

cat > "$MANIFEST_FILE" <<EOF
{
  "name": "sttteampunk.tps_zen",
  "description": "TP-S per-tab MPRIS bridge for Zen Browser",
  "path": "$HOST_SCRIPT",
  "type": "stdio",
  "allowed_extensions": [
    "tps-zen-bridge@sttteampunk.dev"
  ]
}
EOF

echo "Installed native messaging manifest: $MANIFEST_FILE"
echo "Host script: $HOST_SCRIPT"
