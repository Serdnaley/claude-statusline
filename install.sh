#!/bin/sh
# claude-statusline installer — https://github.com/Serdnaley/claude-statusline
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/install.sh | sh
#
# By default we verify statusline.sh against an ed25519 signature published by
# the upstream maintainer. To bypass the check (NOT recommended), export
# CLAUDE_STATUSLINE_INSECURE=1 before piping into sh.

set -e

REPO_RAW="https://raw.githubusercontent.com/Serdnaley/claude-statusline/main"
DEST_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DEST="$DEST_DIR/statusline.sh"
SETTINGS="$DEST_DIR/settings.json"

# Signature verification config.
_SL_SIG_NS="claude-statusline"
_SL_SIG_ID="claude-statusline-publisher"
_SL_PUBKEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDazBy0up3+0vHB8QewxW81cx9ty6DrLpNjGFiSG03k1"

mkdir -p "$DEST_DIR"

tmp_script=$(mktemp)
tmp_sig=$(mktemp)
tmp_signers=$(mktemp)
trap 'rm -f "$tmp_script" "$tmp_sig" "$tmp_signers"' EXIT

echo "→ Downloading statusline.sh"
curl -fsSL "$REPO_RAW/statusline.sh" -o "$tmp_script"

if [ "${CLAUDE_STATUSLINE_INSECURE:-0}" = "1" ]; then
  echo "⚠ CLAUDE_STATUSLINE_INSECURE=1 — skipping signature verification"
elif [ -z "$_SL_PUBKEY" ]; then
  echo "✗ This installer has no embedded public key. Refusing to install."
  echo "  The maintainer must run ./release.sh setup before publishing."
  exit 1
else
  command -v ssh-keygen >/dev/null 2>&1 || {
    echo "✗ ssh-keygen is required to verify the signature."
    echo "  Install OpenSSH or re-run with CLAUDE_STATUSLINE_INSECURE=1."
    exit 1
  }
  echo "→ Downloading statusline.sh.sig"
  curl -fsSL "$REPO_RAW/statusline.sh.sig" -o "$tmp_sig"
  printf '%s namespaces="%s" %s\n' "$_SL_SIG_ID" "$_SL_SIG_NS" "$_SL_PUBKEY" > "$tmp_signers"
  if ssh-keygen -Y verify -f "$tmp_signers" -I "$_SL_SIG_ID" -n "$_SL_SIG_NS" \
       -s "$tmp_sig" < "$tmp_script" >/dev/null 2>&1; then
    echo "✓ Signature verified"
  else
    echo "✗ Signature verification FAILED. Refusing to install."
    echo "  Either the file was tampered with, the maintainer rotated the key, or the"
    echo "  signature file at $REPO_RAW/statusline.sh.sig is out of date."
    exit 1
  fi
fi

mv "$tmp_script" "$DEST"
chmod +x "$DEST"
echo "→ Installed to $DEST"

echo "→ Patching $SETTINGS"
if [ ! -f "$SETTINGS" ]; then
  printf '{"statusLine":{"type":"command","command":"bash %s"}}\n' "$DEST" > "$SETTINGS"
  echo "  (created new settings file)"
else
  if ! command -v jq >/dev/null 2>&1; then
    echo "✗ jq is required to safely patch settings.json."
    echo "  Install jq (brew install jq / apt-get install jq) and re-run, or set manually:"
    echo "    \"statusLine\": {\"type\": \"command\", \"command\": \"bash $DEST\"}"
    exit 1
  fi
  cp "$SETTINGS" "$SETTINGS.bak"
  tmp_settings=$(mktemp)
  jq --arg cmd "bash $DEST" '.statusLine = {type:"command",command:$cmd}' "$SETTINGS" > "$tmp_settings"
  mv "$tmp_settings" "$SETTINGS"
  echo "  (backup written to $SETTINGS.bak)"
fi

cat <<EOF
✓ Installed. Restart Claude Code to see the status line.

  Auto-updates daily, with signature verified against the embedded pubkey.
  Disable with:
    export CLAUDE_STATUSLINE_NO_UPDATE=1
EOF
