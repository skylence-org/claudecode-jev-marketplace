#!/usr/bin/env bash
# core-hud context line against where auto-compact fires (marketplace#32).
# The payload shape is a real Claude Code 2.1.337 statusline payload: on a 1M
# model with the window on `auto`, used_percentage is already against ~400K
# (51,876 tokens read 13, not 5), while context_window_size stays 1,000,000.
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
HUD="$HERE/statusline/core-hud.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; echo "     $2"; }

payload() { # size pct remaining
  jq -nc --argjson s "$1" --argjson p "$2" --argjson r "$3" '{
    model: {id: "claude-haiku-5-5", display_name: "Haiku 5.5"},
    workspace: {project_dir: "/tmp"}, cwd: "/tmp",
    context_window: {context_window_size: $s, used_percentage: $p, remaining_percentage: $r,
      current_usage: {input_tokens: 2, output_tokens: 133, cache_creation_input_tokens: 18837, cache_read_input_tokens: 32904}},
    cost: {total_cost_usd: 0, total_duration_ms: 0}}'
}
hud() { # settings-json payload
  mkdir -p "$T/home/.claude"; printf '%s' "$1" > "$T/home/.claude/settings.json"
  printf '%s' "$2" | HOME="$T/home" bash "$HUD" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g'
}
check() { # name settings payload want...
  name=$1; out=$(hud "$2" "$3"); shift 3
  for w in "$@"; do printf '%s' "$out" | grep -qF -- "$w" || { bad "$name" "missing [$w] in: $(printf '%s' "$out" | grep -F '%' | head -1)"; return; }; done
  ok "$name"
}

check "auto on a 1M model: percent and tokens against 400K" '{}' "$(payload 1000000 13 87)" "13% of 400K" "348K safe"
check "autoCompactWindow \"auto\" reads the same" '{"autoCompactWindow":"auto"}' "$(payload 1000000 13 87)" "13% of 400K" "348K safe"
check "an explicit 1M window measures against 1M" '{"autoCompactWindow":1000000}' "$(payload 1000000 5 95)" "5% of 1M" "948K safe"
check "a per-model window wins over the top level" '{"autoCompactWindow":"auto","modelSettings":{"claude-haiku-5-5":{"autoCompactWindow":"600k"}}}' "$(payload 1000000 9 91)" "9% of 600K" "548K safe"
check "a 200K model is left on its own window" '{}' "$(payload 200000 26 74)" "26% of 200K" "148K safe"

echo "core-hud: $pass passed, $fail failed"
[ "$fail" = 0 ]
