#!/bin/bash
# Sign statusline.sh using the private key stored in 1Password. The key never
# lands on disk — `op read` streams it directly to ssh-keygen via process
# substitution.
#
# Usage:
#   ./release.sh setup   — read the public key from 1Password and patch the
#                           embedded _SL_PUBKEY constants. One-time per
#                           machine / after key rotation.
#   ./release.sh         — sign statusline.sh and write statusline.sh.sig +
#                           statusline.sh.sha256.
#
# Requires bash (process substitution), the 1Password CLI (`op`) signed in to
# the account configured below, and ssh-keygen (preinstalled everywhere).

set -e

HERE="$(cd "$(dirname "$0")" && pwd)"
NAMESPACE="claude-statusline"
IDENTITY="claude-statusline-publisher"

# 1Password lookup. The private key is stored as a Document item (not the
# "SSH Key" category — the op CLI 2.28 panics on UnmarshalJSON for SSH Key
# items). Set these in your shell config so you don't have to pass them
# every time:
#
#   export CLAUDE_STATUSLINE_OP_DOC_UUID=<paste your document UUID>
#   # optional, only if your account or vault differs from the defaults:
#   export CLAUDE_STATUSLINE_OP_ACCOUNT=my.1password.com
#   export CLAUDE_STATUSLINE_OP_VAULT=Personal
OP_ACCOUNT="${CLAUDE_STATUSLINE_OP_ACCOUNT:-my.1password.com}"
OP_VAULT="${CLAUDE_STATUSLINE_OP_VAULT:-Personal}"
OP_DOC_UUID="${CLAUDE_STATUSLINE_OP_DOC_UUID:-}"

[ -n "$OP_DOC_UUID" ] || {
  echo "✗ CLAUDE_STATUSLINE_OP_DOC_UUID is not set."
  echo "  Upload your signing key to 1Password as a Document item, copy its"
  echo "  UUID, and export it (typically in ~/.zshrc or ~/.bashrc):"
  echo "    export CLAUDE_STATUSLINE_OP_DOC_UUID=<uuid>"
  exit 1
}

require_op() {
  command -v op >/dev/null 2>&1 || {
    echo "✗ 1Password CLI (\`op\`) not installed. Install with: brew install --cask 1password-cli"
    exit 1
  }
  op whoami --account "$OP_ACCOUNT" >/dev/null 2>&1 || \
  op account list 2>/dev/null | grep -q "$OP_ACCOUNT" || {
    echo "✗ 1Password account $OP_ACCOUNT not signed in. Run: eval \$(op signin --account $OP_ACCOUNT)"
    exit 1
  }
}

read_pubkey_from_repo() {
  # The public key is committed at signing-key.pub. Strip the trailing
  # comment so it matches the allowed_signers format embedded in consumers.
  awk '{print $1, $2}' "$HERE/signing-key.pub"
}

patch_pubkey() {
  [ -f "$HERE/signing-key.pub" ] || {
    echo "✗ $HERE/signing-key.pub is missing — restore it from 1Password (file attachment on the document item) or your backup."
    exit 1
  }
  pubkey="$(read_pubkey_from_repo)"
  [ -n "$pubkey" ] || { echo "✗ signing-key.pub looks empty or malformed"; exit 1; }
  for f in "$HERE/statusline.sh" "$HERE/install.sh"; do
    [ -f "$f" ] || continue
    awk -v new="_SL_PUBKEY=\"$pubkey\"" '
      /^_SL_PUBKEY=/ { print new; next }
      { print }
    ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
    chmod +x "$f"
  done
}

setup() {
  require_op
  patch_pubkey
  echo "✓ read public key from $HERE/signing-key.pub"
  echo "✓ patched _SL_PUBKEY constants in statusline.sh and install.sh"
  echo
  echo "Private key stays in 1Password (document UUID: $OP_DOC_UUID, vault $OP_VAULT)."
  echo "Next: run ./release.sh to sign statusline.sh, then commit."
}

sign() {
  require_op
  cd "$HERE"
  patch_pubkey
  rm -f statusline.sh.sig

  # ssh-keygen -Y sign opens the -f file twice, which can't be done over a
  # process-substitution pipe. So we spin up a private ssh-agent (separate
  # from any agent the user already has), pipe the key in via stdin so it
  # never touches disk, sign against the pubkey path, then kill the agent.
  eval "$(ssh-agent -s)" >/dev/null
  trap 'ssh-agent -k >/dev/null 2>&1' EXIT
  op document get "$OP_DOC_UUID" --account "$OP_ACCOUNT" \
    | ssh-add - >/dev/null 2>&1
  ssh-keygen -Y sign -f "$HERE/signing-key.pub" \
    -n "$NAMESPACE" statusline.sh >/dev/null
  ssh-agent -k >/dev/null 2>&1
  trap - EXIT
  shasum -a 256 statusline.sh > statusline.sh.sha256
  echo "✓ signed statusline.sh (key stayed inside 1Password)"
  echo "  $(cat statusline.sh.sha256)"

  # Self-test against the embedded pubkey.
  signers="$(mktemp)"
  printf '%s namespaces="%s" %s\n' \
    "$IDENTITY" "$NAMESPACE" "$(read_pubkey_from_repo)" > "$signers"
  if ssh-keygen -Y verify -f "$signers" -I "$IDENTITY" -n "$NAMESPACE" \
       -s statusline.sh.sig < statusline.sh >/dev/null 2>&1; then
    echo "✓ self-verify OK"
  else
    echo "✗ self-verify FAILED — do not push"
    rm -f "$signers"
    exit 1
  fi
  rm -f "$signers"
}

case "${1:-sign}" in
  setup) setup ;;
  sign)  sign ;;
  *) echo "usage: $0 [setup|sign]"; exit 1 ;;
esac
