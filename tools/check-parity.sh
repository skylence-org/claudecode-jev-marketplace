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

JEV=plugins/jev

need() { f=$1; shift; for p in "$@"; do grep -qF -- "$p" "$f" || err "$f missing invariant: $p"; done; }

need "$JEV/hooks/hooks.json" "jev-intent-gate" "jev-research-nudge"
need "$JEV/scripts/jev-questions.json" '"research-nudge"' '"deps-pin"'
need "$JEV/hooks/jev-intent-gate.sh" "deps-pin" "FAIL-OPEN" "exit 2"
need "$JEV/hooks/jev-research-nudge.sh" "research-nudge" "claude-herdr-org-lanes"
need "$JEV/skills/setup/SKILL.md" "/jev:setup" "jev doctor" "jev-questions.json" "deps.pinned-install" "deps.manifest-edit"
# The jev plugin owns only the Jev hooks; the judge and writing-guard live in
# XVE starter, and wiring them here again would fire them twice.
for h in judge-hook writing-guard; do
  grep -qF "$h" "$JEV/hooks/hooks.json" && err "$JEV/hooks/hooks.json wires $h (XVE starter owns it)"
done

# herdr-agent-org lives in skylence-org/rust-binary-org-relay (plugin/, shipped
# on its dist branch); its CI checks its jev against plugins/jev/scripts/jev.

for f in "$JEV/scripts/jev" "$JEV/hooks/jev-intent-gate.sh" "$JEV/hooks/jev-research-nudge.sh"; do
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
