# claudecode-jev-marketplace

[TypeSafe's Jev](https://docs.typesafe.ai) wired into Claude Code.

Jev is a System One model: send a state and typed questions (Choice, Score, Noul), get typed
answers and calibrated probabilities back. No generated text, no parsing, ~100 ms, output
tokens free. That makes it a decision primitive a shell hook can call the way it calls `jq`,
and this marketplace is the place that gets built out. The sibling
[multi-llm-marketplace](https://github.com/skylence-org/multi-llm-marketplace) stays as it is.

Owner: Skylence (github.com/skylence-org).

## Principle

Jev goes only at **event boundaries the system already treats as rare** — a stop, a dispatch,
an accept, an escalation — never on the per-tool-call hot path, and never where a regex,
arithmetic, or a fact probe already answers the question. One request per event; the
questions inside it run in parallel and cost nothing extra. Every call fails open, is cached
by request checksum, and leaves one audit line in `~/.claude/jev-audit.jsonl`. Every question
and threshold lives in one `jev-questions.json` per plugin, overridable per box.

## Plugins

- **`jev`**: the `jev` shell helper and the two Claude Code hooks that ask it instead of
  spawning `claude -p`: `jev-intent-gate` (PreToolUse: is this pinned dependency version backed
  by a registry lookup?) and `jev-research-nudge` (Stop: did the last turn hedge a checkable
  fact?). `/jev:setup` writes the question overlay, probes the key and hands starter's two
  deps rules to Jev. [README](plugins/jev/README.md).
- **`herdr-agent-org`** — the Skylence herdr agent-org, forked from
  `herdr-agent-org-claude` 2.4.1, with Jev at two event boundaries: `tier-gauge` inside
  `dispatch-worker` (L17 TIER BY BRIEF, measured) and `review-gate-check` at accept (L10 review
  gate, measured). Everything else is the upstream org unchanged.
  [README](https://github.com/skylence-org/rust-binary-org-relay/tree/main/plugin). Source, tests and the org-relay binary live in skylence-org/rust-binary-org-relay; the marketplace installs it from that repo's `dist` branch (plugin plus prebuilt binaries, like annotate).
- **`claudecodemonitor-hud-mod`** — the HUD (no statusline): a band above the prompt with
  the session's model and effort beside the ones your settings set, the advisor model, the
  git branch and the context meter against the auto-compact window. Listed here by
  reference: the one copy lives in
  [XVE-BV/claude-marketplace](https://github.com/XVE-BV/claude-marketplace/tree/main/plugins/claudecodemonitor-hud-mod).
  Needs Claude Code 2.1.287 or later.
- **`starter`**: XVE's Claude Code baseline (judge-hook with its full ruleset,
  writing-guard, guidelines as `~/.claude/rules` files, settings, doctor, session-handoff),
  listed by reference from
  [XVE-BV/claude-marketplace](https://github.com/XVE-BV/claude-marketplace/tree/main/plugins/starter).
  Uninstall and purge live in XVE's `destructive` plugin.

## Herdr plugins

`herdr-plugins/` carries the three herdr-side components the org runs on: **org-relay**
(the message bus and wake plane, an MCP daemon whose prebuilt binary `relay-ctl` downloads
from [skylence-org/rust-binary-org-relay](https://github.com/skylence-org/rust-binary-org-relay); L6),
**org-waker** (the legacy crash net) and **aw-context** (ActivityWatch
context). `herdr-setup` installs them with
`herdr plugin install skylence-org/claudecode-jev-marketplace/herdr-plugins/<name>`.

## Install

```
/plugin marketplace add skylence-org/claudecode-jev-marketplace
/plugin install starter@claudecode-jev-marketplace
/plugin install jev@claudecode-jev-marketplace
/plugin install herdr-agent-org@claudecode-jev-marketplace   # instead of herdr-agent-org-claude
/plugin install claudecodemonitor-hud-mod@claudecode-jev-marketplace
/starter:setup
/jev:setup                                                  # after starter's setup
```

Put your key (from https://console.typesafe.ai/keys; never paste it into a chat) in
`~/.config/typesafe/api_key` (one line, `chmod 600`) and restart Claude Code. That works the
same on Windows, macOS and Linux, and reaches processes a shell export never does (herdr
split panes, daemon-routed shell calls). `jev` also honours a `TYPESAFE_API_KEY` environment
variable (it wins when set) and, on macOS, a Keychain item of that name. Without a key every
Jev call is fail-open: hooks allow, dispatches go ungauged, and one stderr line says so.
`sh plugins/jev/scripts/jev doctor` prints which source it found.

## What leaves the box

Every Jev call sends state to TypeSafe. The hooks send the tool input, the last three user
messages and the last twelve shell commands (intent gate) or the last assistant turn
(research nudge); the org sends a lane brief (tier gauge) and, at accept, only file paths,
commit subjects and a `--stat` summary (review gate). A diff is sent only when a repo opts in
with `JEV_SEND_DIFF=1`. Per repo, in `.claude/settings.json` under `env`: `JEV_DISABLE=1`
turns Jev off entirely (every call fails open); `JEV_SEND_DIFF=1` allows the review gate to
send the diff. Hooks and scripts inherit both.

## What is deliberately NOT on Jev

- `writing-guard`: every Write/Edit. Hot path.
- The org-relay nudge watchdog: timing, nothing semantic.
- `run-conduct.sh`: a live model under pressure *is* the subject under test.
- The reviewer lane: finding findings needs generation.
- The architect dry-read gate: the doctrine says the gauge must be the priced worker tier.
- `git.remote-branch-delete`: "does the branch name appear verbatim in a user message" is
  grep's job (judge-hook's `gated` class), not a judgment.

## Development

```bash
sh tools/check-parity.sh                                  # jev twins byte-identical, wiring phrases present
bash plugins/jev/tests/jev.test.sh                    # stub-driven, no key, no tokens
git config core.hooksPath .githooks                       # once per clone
```

Local marketplace for a checkout: `/plugin marketplace add /path/to/this/repo`.

## Thresholds are starting points

Every bar shipped here comes from the vendor's cookbooks and the doctrine's own measurements,
not from this box's data. Jev's calibration is a population property (a 0.7 is right about
70% of the time across many such answers), so the right bar depends on the cost of each kind
of mistake. Read a week of `~/.claude/jev-audit.jsonl`, then move numbers in
`~/.claude/jev-questions.json`. The model is pinned to `jev-1.13.0` for the same reason;
bump `JEV_MODEL` deliberately, after re-reading the audit log against the new version.
