#!/usr/bin/env sh
set -eu

REPO="sneedragon/7cli"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/7cli"
BIN_DIR="${HOME}/.local/bin"

if ! command -v node >/dev/null 2>&1; then
  echo "7cli requires Node.js 20 or newer (https://nodejs.org)." >&2
  exit 1
fi

NODE_MAJOR=$(node -p "process.versions.node.split('.')[0]")
if [ "$NODE_MAJOR" -lt 20 ]; then
  echo "7cli requires Node.js 20+ (found $(node -v))." >&2
  exit 1
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

URL="https://github.com/${REPO}/releases/latest/download/7cli.tar.gz"
echo "Downloading 7cli..."
curl -fsSL "$URL" -o "$TMP/7cli.tar.gz"

rm -rf "$DEST"
mkdir -p "$DEST" "$BIN_DIR"
tar -xzf "$TMP/7cli.tar.gz" -C "$DEST"
chmod +x "$DEST/bin/7cli.mjs" "$DEST/bin/777-rpc.mjs"
ln -sfn "$DEST/bin/7cli.mjs" "$BIN_DIR/7cli"
ln -sfn "$DEST/bin/777-rpc.mjs" "$BIN_DIR/777-rpc"

echo "Installed 7cli to $BIN_DIR/7cli"
case ":$PATH:" in
  *":$BIN_DIR:"*) echo "Run: 7cli" ;;
  *) echo "Add $BIN_DIR to your PATH, then run: 7cli" ;;
esac
