#!/usr/bin/env bash
# One-command installer for the OpenCode v2 GigaChat plugin.
#
#   curl -fsSL https://raw.githubusercontent.com/Widlar/opencode-gigachat-plugin/main/install.sh | bash
#
# Optional, non-interactive:
#   curl -fsSL .../install.sh | GIGACHAT_CREDENTIALS='<key>' GIGACHAT_SCOPE='GIGACHAT_API_PERS' bash
#
# The installer only downloads the release bundle and stores the key in the
# OpenCode service. It does not edit opencode.json: the plugin registers its
# own provider when the config has no `gigachat` entry.
set -euo pipefail

REPO="Widlar/opencode-gigachat-plugin"
ASSET="gigachat-plugin-v2.js"
VERSION="latest"
SCOPE="${GIGACHAT_SCOPE:-GIGACHAT_API_PERS}"
KEY="${GIGACHAT_CREDENTIALS:-}"
DO_AUTH=1
DRY_RUN=0
PLUGIN_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/plugins"

usage() {
  cat <<'EOF'
Usage: install.sh [options]

Options:
  --key <key>          GigaChat authorization key (Base64 Client_ID:Client_Secret)
  --scope <scope>      GIGACHAT_API_PERS (default), GIGACHAT_API_B2B or GIGACHAT_API_CORP
  --version <tag>      Release tag, for example v1.0.3 (default: latest)
  --plugin-dir <dir>   Override the OpenCode plugins directory
  --no-auth            Install the plugin only; do not store credentials
  --dry-run            Download and verify the bundle, change nothing
  -h, --help           Show this help

Environment:
  GIGACHAT_CREDENTIALS  Same as --key
  GIGACHAT_SCOPE        Same as --scope
  XDG_CONFIG_HOME       Respects the standard config location
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --key) KEY="${2:-}"; shift 2 ;;
    --scope) SCOPE="${2:-}"; shift 2 ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    --plugin-dir) PLUGIN_DIR="${2:-}"; shift 2 ;;
    --no-auth) DO_AUTH=0; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [ "$VERSION" = "latest" ]; then
  URL="https://github.com/$REPO/releases/latest/download/$ASSET"
else
  URL="https://github.com/$REPO/releases/download/$VERSION/$ASSET"
fi

fetch() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$1" -o "$2"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$2" "$1"
  else
    echo "Error: curl or wget is required." >&2
    exit 1
  fi
}

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

echo "Downloading $ASSET ($VERSION)..."
fetch "$URL" "$TMP"

size="$(wc -c < "$TMP" | tr -d ' ')"
if [ "$size" -lt 100000 ] || ! grep -q "OpenCode GigaChat plugin" "$TMP"; then
  echo "Error: the downloaded file is not the GigaChat plugin bundle." >&2
  exit 1
fi

if [ "$DRY_RUN" = "1" ]; then
  echo "Dry run OK: $size bytes, bundle signature found."
  echo "Would install to: $PLUGIN_DIR/$ASSET"
  exit 0
fi

mkdir -p "$PLUGIN_DIR"
if [ -f "$PLUGIN_DIR/$ASSET" ]; then
  cp "$PLUGIN_DIR/$ASSET" "$PLUGIN_DIR/$ASSET.bak-$(date +%Y%m%d-%H%M%S)"
fi
install -m 0644 "$TMP" "$PLUGIN_DIR/$ASSET"
echo "Installed: $PLUGIN_DIR/$ASSET"

if [ "$DO_AUTH" = "1" ] && [ -z "$KEY" ] && [ -r /dev/tty ]; then
  printf 'GigaChat authorization key (Base64 Client_ID:Client_Secret): ' >/dev/tty
  IFS= read -rs KEY < /dev/tty || true
  printf '\n' >/dev/tty
fi

if [ "$DO_AUTH" = "1" ]; then
  if [ -n "$KEY" ]; then
    if command -v opencode >/dev/null 2>&1; then
      opencode service set env GIGACHAT_CREDENTIALS "$KEY" >/dev/null
      opencode service set env GIGACHAT_SCOPE "$SCOPE" >/dev/null
      echo "Credentials stored in the OpenCode service (scope: $SCOPE)."
    else
      echo
      echo "OpenCode CLI not found. Export these variables in your shell:"
      echo "  export GIGACHAT_CREDENTIALS='<your key>'"
      echo "  export GIGACHAT_SCOPE='$SCOPE'"
    fi
  else
    echo
    echo "No key provided. Set GIGACHAT_CREDENTIALS or rerun with --key."
    echo "Example:"
    echo "  curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | GIGACHAT_CREDENTIALS='<key>' bash"
  fi
fi

cat <<EOF

Done. Start a new OpenCode session and choose:

  gigachat/GigaChat-3-Ultra

Or from a terminal:

  opencode run -m gigachat/GigaChat-3-Ultra "Hello"

The plugin registers the \`gigachat\` provider automatically. If you prefer
\`/connect\` and a fixed local port, declare the provider in
~/.config/opencode/opencode.json(c) — see the README.
EOF
