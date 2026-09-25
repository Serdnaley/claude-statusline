#!/bin/sh
# Regenerate the PNG previews shown in README.md and DEMO.md.
# Usage:  ./previews/generate.sh
# Requires: python3 + Pillow (pip install pillow), jq, the local statusline.sh
#
# Each preview is rendered by piping the exact JSON envelope Claude Code sends
# on stdin into statusline.sh — so what you see is what Claude shows you.

set -e

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$HERE/.." && pwd)"
STATUSLINE="$REPO_DIR/statusline.sh"
RENDER="$HERE/render.py"

[ -f "$STATUSLINE" ] || { echo "✗ statusline.sh not found at $STATUSLINE"; exit 1; }
[ -f "$RENDER" ]     || { echo "✗ render.py not found at $RENDER"; exit 1; }

# Mock cwd: a /tmp dir named `claude-statusline` on branch `feat/hello-world`.
MOCK_BRANCH="feat/hello-world"
MOCK_CWD="${TMPDIR:-/tmp}/claude-statusline-preview-cwd/claude-statusline"
mkdir -p "$MOCK_CWD"
if [ ! -d "$MOCK_CWD/.git" ]; then
  git -C "$MOCK_CWD" init -q -b "$MOCK_BRANCH"
else
  git -C "$MOCK_CWD" symbolic-ref HEAD "refs/heads/$MOCK_BRANCH"
fi

# A second cwd that's NOT a git repo (for the "no branch" demo).
NOGIT_CWD="${TMPDIR:-/tmp}/claude-statusline-preview-nogit/claude-statusline"
mkdir -p "$NOGIT_CWD"
rm -rf "$NOGIT_CWD/.git"

# Empty HOME for the "no account" demos. Suppresses the OAuth account name lookup
# by pointing at a directory without a .claude.json file.
NO_ACCOUNT_HOME="${TMPDIR:-/tmp}/claude-statusline-preview-noaccount"
mkdir -p "$NO_ACCOUNT_HOME"

render_one() {
  name="$1"; json="$2"; extra_env="${3:-}"
  echo "→ $name"
  if [ -n "$extra_env" ]; then
    printf '%s\n' "$json" \
      | env $extra_env CLAUDE_STATUSLINE_NO_UPDATE=1 sh "$STATUSLINE" \
      | python3 "$RENDER" "$HERE/$name.png"
  else
    printf '%s\n' "$json" \
      | CLAUDE_STATUSLINE_NO_UPDATE=1 sh "$STATUSLINE" \
      | python3 "$RENDER" "$HERE/$name.png"
  fi
}

# Build a minimal JSON payload. Args: model_display_name, context_pct, [effort], [cwd]
build_json() {
  _model="$1"
  _pct="$2"
  _effort="${3:-}"
  _cwd="${4:-$MOCK_CWD}"
  _effort_json=""
  [ -n "$_effort" ] && _effort_json=",\"effort\":{\"level\":\"$_effort\"}"
  cat <<EOF
{"model":{"display_name":"$_model"},"cwd":"$_cwd","cost":{"total_cost_usd":1.24,"total_duration_ms":862000},"context_window":{"used_percentage":$_pct}$_effort_json}
EOF
}

# === Hero (README) — full default state with rate limits ===
render_one 1-opus-1m "{
  \"model\": {\"display_name\": \"Opus 5.5 (1M context)\"},
  \"cwd\": \"$MOCK_CWD\",
  \"cost\": {\"total_cost_usd\": 1.24, \"total_duration_ms\": 862000},
  \"context_window\": {\"used_percentage\": 32.5},
  \"effort\": {\"level\": \"xhigh\"},
  \"rate_limits\": {
    \"five_hour\": {\"used_percentage\": 38, \"resets_at\": \"2026-05-26T02:00:00Z\"},
    \"seven_day\": {\"used_percentage\": 11, \"resets_at\": \"2026-06-01T00:00:00Z\"}
  }
}"

# === Model name (default vs non-default) ===
render_one model-opus-1m    "$(build_json 'Opus 5.5 (1M context)'    32)"
render_one model-sonnet     "$(build_json 'Sonnet 5'                 32)"
render_one model-haiku      "$(build_json 'Haiku 4.5'                32)"
render_one model-opus-older "$(build_json 'Opus 4.7 (1M context)'    32)"

# === Effort indicator ===
for level in low medium high xhigh auto; do
  render_one "effort-$level" "$(build_json 'Opus 5.5 (1M context)' 32 "$level")"
done
render_one effort-none "$(build_json 'Opus 5.5 (1M context)' 32)"

# === Context window bar (color thresholds + fill) ===
for pct in 0 30 65 70 89 90 95 100; do
  render_one "bar-$pct" "$(build_json 'Opus 5.5 (1M context)' "$pct")"
done

# === Directory + branch (git vs non-git cwd) ===
render_one branch-with    "$(build_json 'Opus 5.5 (1M context)' 32 '' "$MOCK_CWD")"
render_one branch-without "$(build_json 'Opus 5.5 (1M context)' 32 '' "$NOGIT_CWD")"

# === Second line (account + rate limits) ===
# Full — account + 5h + 7d
render_one second-full "{
  \"model\":{\"display_name\":\"Opus 5.5 (1M context)\"},
  \"cwd\":\"$MOCK_CWD\",
  \"cost\":{\"total_cost_usd\":1.24,\"total_duration_ms\":862000},
  \"context_window\":{\"used_percentage\":32},
  \"rate_limits\":{
    \"five_hour\":{\"used_percentage\":38,\"resets_at\":\"2026-05-26T02:00:00Z\"},
    \"seven_day\":{\"used_percentage\":11,\"resets_at\":\"2026-06-01T00:00:00Z\"}
  }
}"
# Account + 5h only
render_one second-session "{
  \"model\":{\"display_name\":\"Opus 5.5 (1M context)\"},
  \"cwd\":\"$MOCK_CWD\",
  \"cost\":{\"total_cost_usd\":1.24,\"total_duration_ms\":862000},
  \"context_window\":{\"used_percentage\":32},
  \"rate_limits\":{
    \"five_hour\":{\"used_percentage\":38,\"resets_at\":\"2026-05-26T02:00:00Z\"}
  }
}"
# Account + 7d only
render_one second-week "{
  \"model\":{\"display_name\":\"Opus 5.5 (1M context)\"},
  \"cwd\":\"$MOCK_CWD\",
  \"cost\":{\"total_cost_usd\":1.24,\"total_duration_ms\":862000},
  \"context_window\":{\"used_percentage\":32},
  \"rate_limits\":{
    \"seven_day\":{\"used_percentage\":11,\"resets_at\":\"2026-06-01T00:00:00Z\"}
  }
}"
# Account only (no rate limits)
render_one second-account-only "$(build_json 'Opus 5.5 (1M context)' 32)"
# Rate limits without account (HOME points at empty dir)
render_one second-no-account "{
  \"model\":{\"display_name\":\"Opus 5.5 (1M context)\"},
  \"cwd\":\"$MOCK_CWD\",
  \"cost\":{\"total_cost_usd\":1.24,\"total_duration_ms\":862000},
  \"context_window\":{\"used_percentage\":32},
  \"rate_limits\":{
    \"five_hour\":{\"used_percentage\":38,\"resets_at\":\"2026-05-26T02:00:00Z\"},
    \"seven_day\":{\"used_percentage\":11,\"resets_at\":\"2026-06-01T00:00:00Z\"}
  }
}" "HOME=$NO_ACCOUNT_HOME"
# Nothing — no account, no rate limits → single line only
render_one single-line "$(build_json 'Opus 5.5 (1M context)' 32)" "HOME=$NO_ACCOUNT_HOME"

# === Rate-limit thresholds (S/W: cyan < 60%, yellow 60–89%, red ≥ 90%) ===
# Both in yellow band
render_one limits-warn "{
  \"model\":{\"display_name\":\"Opus 5.5 (1M context)\"},
  \"cwd\":\"$MOCK_CWD\",
  \"cost\":{\"total_cost_usd\":1.24,\"total_duration_ms\":862000},
  \"context_window\":{\"used_percentage\":32},
  \"rate_limits\":{
    \"five_hour\":{\"used_percentage\":75,\"resets_at\":\"2026-05-26T02:00:00Z\"},
    \"seven_day\":{\"used_percentage\":65,\"resets_at\":\"2026-06-01T00:00:00Z\"}
  }
}"
# Both in red band
render_one limits-critical "{
  \"model\":{\"display_name\":\"Opus 5.5 (1M context)\"},
  \"cwd\":\"$MOCK_CWD\",
  \"cost\":{\"total_cost_usd\":1.24,\"total_duration_ms\":862000},
  \"context_window\":{\"used_percentage\":32},
  \"rate_limits\":{
    \"five_hour\":{\"used_percentage\":95,\"resets_at\":\"2026-05-26T02:00:00Z\"},
    \"seven_day\":{\"used_percentage\":92,\"resets_at\":\"2026-06-01T00:00:00Z\"}
  }
}"
# Mixed — S critical (red), W still cool (cyan)
render_one limits-mixed "{
  \"model\":{\"display_name\":\"Opus 5.5 (1M context)\"},
  \"cwd\":\"$MOCK_CWD\",
  \"cost\":{\"total_cost_usd\":1.24,\"total_duration_ms\":862000},
  \"context_window\":{\"used_percentage\":32},
  \"rate_limits\":{
    \"five_hour\":{\"used_percentage\":95,\"resets_at\":\"2026-05-26T02:00:00Z\"},
    \"seven_day\":{\"used_percentage\":22,\"resets_at\":\"2026-06-01T00:00:00Z\"}
  }
}"

# Remove the older numbered scenarios that DEMO.md no longer references.
rm -f "$HERE/2-sonnet-red.png" "$HERE/3-yellow-bar.png" "$HERE/4-red-bar.png"

echo "✓ Wrote $HERE/*.png"
