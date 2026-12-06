# jev

[TypeSafe's Jev](https://docs.typesafe.ai) as a decision primitive for Claude Code hooks: the
`jev` shell helper and two hooks that ask it a question instead of spawning `claude -p`.

The rest of the baseline (judge-hook and its ruleset, writing-guard, guidelines, settings,
doctor, session-handoff) lives in [XVE starter](https://github.com/XVE-BV/claude-marketplace).
This plugin is the Jev layer on top of it, and works without it too.

## What it ships

| Component | Where | What it does |
|-----------|-------|--------------|
| `jev-intent-gate.sh` | `hooks/`, `PreToolUse` | The dependency version-pin rules, decided by Jev: regex pre-match, then ONE request asking whether the pinned version is backed by a registry lookup or the lockfile (`lookup_seen`) and whether the edit raises a version (`raises_version`). Blocks with a templated reason naming the numbers. |
| `jev-research-nudge.sh` | `hooks/`, `Stop` | A hedged, checkable factual claim in the last turn gets one nudge to verify it. Regex hedge gate, then ONE Jev Noul. Silent in agent-org sessions. |
| `scripts/jev` | `scripts/` | The one door to the API: `jev ask <set>`, `jev threshold`, `jev sets`, `jev doctor`, `jev cache-clear`. Fail-open, response cache, audit log (`~/.claude/jev-audit.jsonl`), `JEV_STUB_ANSWERS` for tests. POSIX sh + curl + jq. |
| `scripts/jev-questions.json` | `scripts/` | Every Jev question and threshold, in one file. |
| `~/.claude/jev-questions.json` | your machine | Overlay, empty by default; same shape, recursively merged, for tuning thresholds per box. |
| `/jev:setup` | skill | Writes that overlay if absent, runs `jev doctor`, and disables starter's two deps rules (below). |

## Install

```
/plugin marketplace add skylence-org/claudecode-jev-marketplace
/plugin install jev@claudecode-jev-marketplace
/jev:setup
```

## With starter's judge-hook

Starter's judge ruleset includes `deps.pinned-install` and `deps.manifest-edit`, decided by a
`claude -p` subprocess. jev-intent-gate decides the same two rules with Jev. With both on, every
pinned install is judged twice. Add the two ids to `disable` in `~/.claude/judge-rules.json`:

```json
{ "disable": ["deps.pinned-install", "deps.manifest-edit"] }
```

`/jev:setup` does this for you when that file exists, keeping every other key.

## The key

Put the key (from https://console.typesafe.ai/keys) where `jev` looks for it. Never paste it
into a chat. First hit wins, and `jev doctor` prints which one it used:

| Place | OS | Reaches | Notes |
|---|---|---|---|
| **`~/.config/typesafe/api_key`**, one line, `chmod 600`. **Recommended.** | Windows, macOS, Linux | every process of your user: Claude Code hooks, herdr split panes, daemon-routed shell calls, launchd-started services | `TYPESAFE_API_KEY_FILE` overrides the path. |
| `TYPESAFE_API_KEY` environment variable | all | only processes that inherit it | Wins over the file when both are set. Does **not** reach a herdr pane or a daemon unless set for that process. |
| macOS Keychain, generic password, service `TYPESAFE_API_KEY` | macOS | interactive sessions | `security add-generic-password -a "$USER" -s TYPESAFE_API_KEY -w '<key>' -U`. Read only when the two above are absent. |

```bash
mkdir -p ~/.config/typesafe && printf '%s\n' '<key>' > ~/.config/typesafe/api_key && chmod 600 ~/.config/typesafe/api_key
```

Restart Claude Code so the hooks take effect. Without a key both hooks are inert and say so
once on stderr. Both fail open, so they can only ever add a block, never remove one.

## Request budget

Both hooks are gated by a regex before Jev is asked, so a normal session makes a handful of
calls: the intent gate only on a pinned install or a manifest edit, the nudge only on a stop
whose last turn contains a hedge word. Each call is a few hundred input tokens at $0.042 per
million; output is free. Measured round trips from Western Europe: 1.1 to 1.5 s. Hook timeout
is 5 s (`JEV_TIMEOUT`).

## Reading the audit log

```bash
tail -n 20 ~/.claude/jev-audit.jsonl | jq -c '{ts, set, ms, answers}'
```

A week of that is what the thresholds should be tuned against. Jev's calibration is a
population property: a 0.7 means "right about 70% of the time across many such answers", so
pick each bar from the cost of that kind of mistake, then set it in `~/.claude/jev-questions.json`.

## Tests

```bash
bash plugins/jev/tests/jev.test.sh   # jev helper + both hooks; stub-driven, no key, no tokens
```
