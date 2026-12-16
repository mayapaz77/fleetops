#!/usr/bin/env bash
set -euo pipefail

SERVER_NAME="${1:-server1}"
MULTIPASS="$(command -v multipass.exe)"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$PROJECT_DIR/infrastructure/${SERVER_NAME}.yaml"
RESOURCE_FILE="$PROJECT_DIR/infrastructure/${SERVER_NAME}.env"

if [[ ! -f "$CONFIG" ]]; then
    echo "Error: Configuration file not found: $CONFIG" >&2
    exit 1
fi

CONFIG_WIN="$(wslpath -w "$CONFIG")"

"$MULTIPASS" version

if "$MULTIPASS" list --format csv | cut -d, -f1 | grep -Fxq "$SERVER_NAME"; then
    echo "$SERVER_NAME already exists. Skipping creation."
    exit 0
fi

if [[ ! -f "$RESOURCE_FILE" ]]; then
    echo "Error: Resource file not found: $RESOURCE_FILE" >&2
    exit 1
fi

source "$RESOURCE_FILE"

"$MULTIPASS" launch 24.04 \
  --name "$SERVER_NAME" \
  --cpus "$CPU" \
  --memory "$MEM" \
  --disk "$DISK" \
  --cloud-init "$CONFIG_WIN"
