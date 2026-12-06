#!/bin/sh
# check-parity: the `jev` helper ships as a byte-identical twin in every plugin
# that calls Jev (plugins install separately, so no cross-plugin import
# exists), and the load-bearing wiring phrases must be present where the
# doctrine says they are. The failure class this catches is one copy patched
# and its sibling forgotten.
set -u
cd "$(dirname "$0")/.." || exit 1
fail=0
err() { echo "parity: $*"; fail=1; }

CORE=plugins/core


need() { f=$1; shift; for p in "$@"; do grep -qF -- "$p" "$f" || err "$f missing invariant: $p"; done; }

need "$CORE/hooks/hooks.json" "judge-hook" "writing-guard" "jev-intent-gate" "jev-research-nudge"
need "$CORE/scripts/jev-questions.json" '"research-nudge"' '"deps-pin"'
need "$CORE/hooks/jev-intent-gate.sh" "deps-pin" "FAIL-OPEN" "exit 2"
need "$CORE/hooks/jev-research-nudge.sh" "research-nudge" "claude-herdr-org-lanes"
need "$CORE/skills/setup/SKILL.md" "/core:setup" "jev doctor" "jev-questions.json" "core:guidelines"
need "$CORE/skills/doctor/SKILL.md" "/core:doctor" "== jev =="
need "$CORE/templates/claude-md.md" "<!-- BEGIN core:guidelines -->"
# jev-intent-gate owns the dependency-pin judgments; a copy of either rule in
# judge-rules.json would judge every pinned install twice.
for id in deps.pinned-install deps.manifest-edit; do
  grep -qF "\"$id\"" "$CORE/hooks/judge-rules.json" && err "$CORE/hooks/judge-rules.json still ships $id (jev-intent-gate owns it)"
done
grep -qF 'research-nudge.sh' "$CORE/hooks/hooks.json" && ! grep -qF 'jev-research-nudge.sh' "$CORE/hooks/hooks.json" && err "hooks.json wires the haiku research-nudge instead of jev-research-nudge"

# herdr-agent-org lives in skylence-org/rust-binary-org-relay (plugin/, shipped
# on its dist branch); its CI checks its jev against plugins/core/scripts/jev.

for f in "$CORE/scripts/jev" "$CORE/hooks/judge-hook.sh" "$CORE/hooks/writing-guard.sh" "$CORE/hooks/jev-intent-gate.sh" "$CORE/hooks/jev-research-nudge.sh" "$CORE/statusline/core-hud.sh"; do
  [ -x "$f" ] || err "$f is not executable"
done

# org-relay: the daemon is built and released in skylence-org/rust-binary-org-relay;
# relay-ctl pins which release it downloads. The pinned version and the
# herdr plugin manifest must agree.
RELAY=herdr-plugins/org-relay
cver() { sed -n 's/^version = "\(.*\)"/\1/p' | head -1; }
pv=$(cver < "$RELAY/herdr-plugin.toml")
rv=$(sed -n 's/^RELAY_VERSION=//p' "$RELAY/relay-ctl" | head -1)
[ -n "$rv" ] || err "$RELAY/relay-ctl: RELAY_VERSION not found"
[ "$rv" = "$pv" ] || err "$RELAY: relay-ctl pins $rv but herdr-plugin.toml says $pv"

if [ "$fail" = 0 ]; then echo "parity: OK"; else echo "parity: FAILED"; exit 1; fi
