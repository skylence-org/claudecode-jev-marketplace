---
name: setup
description: One-shot setup for the jev plugin. Writes an empty ~/.claude/jev-questions.json overlay if absent, probes the TypeSafe key with `jev doctor`, and, when XVE starter's ~/.claude/judge-rules.json exists, disables its deps.pinned-install and deps.manifest-edit rules so jev-intent-gate judges each pin once.
disable-model-invocation: true
---

# /jev:setup

Run each block exactly as written, then report what each printed. The hooks themselves need no setup: the plugin registers them via its own `hooks/hooks.json`.

## Step 1: write the question overlay (only if absent)

Every Jev question and threshold ships in `$CLAUDE_PLUGIN_ROOT/scripts/jev-questions.json`. `~/.claude/jev-questions.json` is an overlay of the same shape, recursively merged over it; it starts empty and is where thresholds get tuned after reading `~/.claude/jev-audit.jsonl`.

```bash
Q=~/.claude/jev-questions.json
if [ ! -f "$Q" ]; then
  jq -n '{_comment: "Local overlay for the jev question sets. Same shape as the plugin'\''s scripts/jev-questions.json ({sets: {<set>: {thresholds: {...}, questions: {...}}}}), recursively merged over it. Empty means the shipped questions and thresholds are fully active. Tune thresholds here after reading ~/.claude/jev-audit.jsonl; never edit the plugin file.", sets: {}}' > "$Q"
  echo "wrote empty overlay $Q"
elif jq -e 'type == "object"' "$Q" >/dev/null 2>&1; then
  echo "$Q already present, left as-is"
else
  echo "$Q is NOT valid JSON: it is ignored until fixed (the shipped thresholds stay active)"
fi
```

## Step 2: probe the key

The key is never written by this skill and never pasted into a chat. `jev` reads `TYPESAFE_API_KEY`, then `~/.config/typesafe/api_key` (recommended, `chmod 600`), then on macOS the Keychain service `TYPESAFE_API_KEY`.

```bash
sh "$CLAUDE_PLUGIN_ROOT/scripts/jev" doctor \
  || echo 'jev: key missing or the API unreachable. Both Jev hooks stay inert (fail-open) until a key is in place and Claude Code is restarted.'
```

## Step 3: hand the deps rules to Jev in starter's judge overlay

XVE starter's judge-hook also decides `deps.pinned-install` and `deps.manifest-edit` (with `claude -p`). Disabling them there means each pin is judged once, by jev-intent-gate. Skipped when starter's overlay is absent; idempotent; other keys are kept.

```bash
J="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/judge-rules.json"
if [ ! -f "$J" ]; then
  echo "$J absent: nothing to disable. If you use starter, run /starter:setup, then re-run /jev:setup."
elif ! jq -e 'type == "object"' "$J" >/dev/null 2>&1; then
  echo "$J is not valid JSON: left untouched"
elif jq -e '(.disable // []) | index("deps.pinned-install") and index("deps.manifest-edit")' "$J" >/dev/null; then
  echo "deps rules already disabled in $J"
else
  tmp=$(mktemp)
  jq '.disable = ((.disable // []) + (["deps.pinned-install","deps.manifest-edit"] - (.disable // [])))' "$J" > "$tmp" \
    && cp "$J" "$J.bak.$(date +%Y%m%d%H%M%S)" && mv "$tmp" "$J" \
    && echo "disabled deps.pinned-install and deps.manifest-edit in $J"
fi
```
