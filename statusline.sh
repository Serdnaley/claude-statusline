#!/bin/sh
# claude-statusline — https://github.com/Serdnaley/claude-statusline
# Self-updating statusline for Claude Code. Auto-updates once per 24h in the background.
# Disable updates with: export CLAUDE_STATUSLINE_NO_UPDATE=1

_SL_RAW="https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/statusline.sh"
_SL_SIG_RAW="https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/statusline.sh.sig"
_SL_TTL=86400
_SL_SIG_NS="claude-statusline"
_SL_SIG_ID="claude-statusline-publisher"
# Public key pinned to this installed copy. Updates that don't verify against this key
# are rejected. To trust a different publisher, edit this constant by hand.
_SL_PUBKEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDazBy0up3+0vHB8QewxW81cx9ty6DrLpNjGFiSG03k1"

_sl_self_update() {
  [ "$CLAUDE_STATUSLINE_NO_UPDATE" = "1" ] && return
  _self="$1"
  [ -f "$_self" ] || return
  [ -n "$_SL_PUBKEY" ] || return  # no key embedded → never self-update
  command -v ssh-keygen >/dev/null 2>&1 || return

  # Per-install throttle stamp: hash of the script path. Multiple installs
  # (e.g. ~/.claude/statusline.sh, ~/.claude-work/statusline.sh) each track
  # their own update window so one install's refresh doesn't skip the others.
  _SL_STAMP_KEY=$(printf '%s' "$_self" | shasum 2>/dev/null | cut -c1-12)
  _SL_STAMP="${TMPDIR:-/tmp}/.claude-statusline-update-${_SL_STAMP_KEY:-shared}"

  # Read the throttle stamp. Skip symlinks (defends against another user on a
  # shared /tmp pre-creating $_SL_STAMP as a symlink to e.g. ~/.bashrc) and
  # only accept all-digit contents so a poisoned stamp can't break $((...)).
  _last=0
  if [ -f "$_SL_STAMP" ] && [ ! -L "$_SL_STAMP" ]; then
    _maybe=$(cat "$_SL_STAMP" 2>/dev/null)
    case "$_maybe" in
      ''|*[!0-9]*) ;;
      *) _last=$_maybe ;;
    esac
  fi
  _now=$(date +%s)
  [ $((_now - _last)) -lt "$_SL_TTL" ] && return

  _tmp=$(mktemp 2>/dev/null) || return
  _sig=$(mktemp 2>/dev/null) || { rm -f "$_tmp"; return; }
  _signers=$(mktemp 2>/dev/null) || { rm -f "$_tmp" "$_sig"; return; }
  printf '%s namespaces="%s" %s\n' "$_SL_SIG_ID" "$_SL_SIG_NS" "$_SL_PUBKEY" > "$_signers"
  if curl -fsSL --max-time 5 "$_SL_RAW"     -o "$_tmp" 2>/dev/null \
     && curl -fsSL --max-time 5 "$_SL_SIG_RAW" -o "$_sig" 2>/dev/null \
     && [ -s "$_tmp" ] && head -n1 "$_tmp" | grep -q '^#!' \
     && ssh-keygen -Y verify -f "$_signers" -I "$_SL_SIG_ID" -n "$_SL_SIG_NS" \
          -s "$_sig" < "$_tmp" >/dev/null 2>&1; then
    chmod +x "$_tmp" && mv "$_tmp" "$_self"
  else
    rm -f "$_tmp"
  fi
  rm -f "$_sig" "$_signers"

  # Write the stamp atomically: write to a unique mktemp file, then rename it
  # over $_SL_STAMP. rename() replaces the directory entry without following
  # symlinks, so a pre-existing symlink at $_SL_STAMP can't redirect the
  # write to an attacker-chosen file.
  if _stamp_tmp=$(mktemp 2>/dev/null); then
    date +%s > "$_stamp_tmp"
    mv -f "$_stamp_tmp" "$_SL_STAMP" 2>/dev/null || rm -f "$_stamp_tmp"
  fi
}
_sl_self_update "$0" &

input=$(cat)

MODEL=$(echo "$input" | jq -r '.model.display_name' | sed -E 's/\(([^ ]+) context\)/\1/')
DIR=$(echo "$input" | jq -r '.cwd')
COST=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
DURATION_MS=$(echo "$input" | jq -r '.cost.total_duration_ms // 0')
SESSION_PCT=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' | cut -d. -f1)
WEEK_PCT=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' | cut -d. -f1)
SESSION_RESET=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
WEEK_RESET=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')

CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME}"
CONFIG_FILE="$CONFIG_DIR/.claude.json"
[ -f "$CONFIG_FILE" ] || CONFIG_FILE="$HOME/.claude.json"
ACCOUNT=""
[ -f "$CONFIG_FILE" ] && ACCOUNT=$(jq -r '.oauthAccount.emailAddress // .oauthAccount.displayName // empty' "$CONFIG_FILE" 2>/dev/null)
ACCOUNT="${ACCOUNT%%@*}"

fmt_reset() {
  ts="$1"
  [ -z "$ts" ] && return
  case "$ts" in
    ''|*[!0-9]*)
      ts="${ts%%.*}"; ts="${ts%Z}"
      epoch=$(date -j -u -f "%Y-%m-%dT%H:%M:%S" "$ts" +%s 2>/dev/null) || return ;;
    *)
      epoch="$ts" ;;
  esac
  now=$(date -u +%s)
  diff=$((epoch - now))
  [ "$diff" -le 0 ] && { printf "now"; return; }
  d=$((diff / 86400)); h=$(((diff % 86400) / 3600)); m=$(((diff % 3600) / 60))
  if [ "$d" -gt 0 ]; then printf "%dd%dh" "$d" "$h"
  elif [ "$h" -gt 0 ]; then printf "%dh%dm" "$h" "$m"
  else printf "%dm" "$m"; fi
}

DIM='\033[2m'
DIM_CYAN='\033[2;36m'
DIM_GREEN='\033[2;32m'
DIM_YELLOW='\033[2;33m'
DIM_RED='\033[2;31m'
BOLD_RED='\033[1;31m'
RESET='\033[0m'

# Show red unless model is Opus with 1M context
_MODEL_LOWER=$(echo "$MODEL" | tr '[:upper:]' '[:lower:]')
if echo "$_MODEL_LOWER" | grep -qi "opus" && echo "$_MODEL_LOWER" | grep -qi "1m"; then
  MODEL_COLOR="$DIM"
else
  MODEL_COLOR="$BOLD_RED"
fi

if [ "$PCT" -ge 90 ]; then BAR_COLOR="$DIM_RED"
elif [ "$PCT" -ge 70 ]; then BAR_COLOR="$DIM_YELLOW"
else BAR_COLOR="$DIM_GREEN"; fi

FILLED=$((PCT / 10)); EMPTY=$((10 - FILLED))
BAR=$(printf "%${FILLED}s" | tr ' ' '#')$(printf "%${EMPTY}s" | tr ' ' '-')

MINS=$((DURATION_MS / 60000)); SECS=$(((DURATION_MS % 60000) / 1000))
EFFORT=$(echo "$input" | jq -r '.effort.level // empty')
case "$EFFORT" in
  low)        EFFORT_SHORT="l"  ;;
  medium)     EFFORT_SHORT="m"  ;;
  high)       EFFORT_SHORT="h"  ;;
  xhigh|x-high|extra-high) EFFORT_SHORT="xh" ;;
  auto)       EFFORT_SHORT="a"  ;;
  *)          EFFORT_SHORT="$EFFORT" ;;
esac

BRANCH=""
git -C "$DIR" --no-optional-locks rev-parse --git-dir > /dev/null 2>&1 && \
  BRANCH=$(git -C "$DIR" --no-optional-locks branch --show-current 2>/dev/null)

DIR_NAME=$(basename "$DIR")
COST_FMT=$(printf '$%.2f' "$COST")

SEP="${DIM}|${RESET}"
printf "${MODEL_COLOR}%s${RESET}" "$MODEL"
[ -n "$EFFORT_SHORT" ] && printf " ${DIM}%s${RESET}" "$EFFORT_SHORT"
printf " ${SEP} ${DIM_CYAN}%s${RESET}" "$DIR_NAME"
[ -n "$BRANCH" ] && printf " ${SEP} ${DIM_CYAN}%s${RESET}" "$BRANCH"
printf " ${SEP} ${BAR_COLOR}%s${RESET} ${DIM}%s%%${RESET} ${SEP} ${DIM_YELLOW}%s${RESET} ${SEP} ${DIM}%dm%ds${RESET}" "$BAR" "$PCT" "$COST_FMT" "$MINS" "$SECS"

if [ -n "$SESSION_PCT" ] || [ -n "$WEEK_PCT" ] || [ -n "$ACCOUNT" ]; then
  printf "\n"
  if [ -n "$ACCOUNT" ]; then
    printf "${DIM}%s${RESET}" "$ACCOUNT"
    { [ -n "$SESSION_PCT" ] || [ -n "$WEEK_PCT" ]; } && printf " ${SEP} "
  fi
  if [ -n "$SESSION_PCT" ]; then
    SR=$(fmt_reset "$SESSION_RESET")
    if [ "$SESSION_PCT" -ge 90 ]; then SC="$DIM_RED"
    elif [ "$SESSION_PCT" -ge 60 ]; then SC="$DIM_YELLOW"
    else SC="$DIM_CYAN"; fi
    printf "${DIM}S ${RESET}${SC}%s%%${RESET}" "$SESSION_PCT"
    [ -n "$SR" ] && printf " ${DIM}%s${RESET}" "$SR"
  fi
  [ -n "$SESSION_PCT" ] && [ -n "$WEEK_PCT" ] && printf " ${SEP} "
  if [ -n "$WEEK_PCT" ]; then
    WR=$(fmt_reset "$WEEK_RESET")
    if [ "$WEEK_PCT" -ge 90 ]; then WC="$DIM_RED"
    elif [ "$WEEK_PCT" -ge 60 ]; then WC="$DIM_YELLOW"
    else WC="$DIM_CYAN"; fi
    printf "${DIM}W ${RESET}${WC}%s%%${RESET}" "$WEEK_PCT"
    [ -n "$WR" ] && printf " ${DIM}%s${RESET}" "$WR"
  fi
fi
