#!/bin/sh
# relay-ctl install-daemon, link-cli and status. The installed daemon and CLI
# run from copies under ~/.local/libexec/org-relay, so the source checkout may
# move or go. HOME, port and TMPDIR are temporary; launchctl, lsof, curl and
# sleep are stubs: nothing here may reach a real daemon.
# TEST_SH picks the shell that runs relay-ctl (default sh).
set -u
SRC=$(cd "$(dirname "$0")/.." && pwd)
SH=$(command -v "${TEST_SH:-sh}") || { echo "no shell ${TEST_SH:-}" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "relay-ctl install: SKIP (jq missing)"; [ -n "${CI:-}" ] && exit 1; exit 0; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/stub" "$T/state" "$T/tmp" "$T/nojq"
ln -s "$(command -v jq)" "$T/stub/jq"
export STATE="$T/state" TMPDIR="$T/tmp" ORG_RELAY_PORT=7467
unset RELAY_CTL_BIN_DIR ORG_RELAY_BIN ORG_RELAY_DB ORG_RELAY_ALLOW_DIRTY ORG_RELAY_NUDGE_HELPER HERDR_BIN_PATH

# launchctl stands for the daemon: a (re)start serves the sha of `current`.
cat > "$T/stub/launchctl" <<'EOF'
#!/bin/sh
case "$1" in
  bootstrap|load|kickstart)
    sha=$("$HOME/.local/libexec/org-relay/current" --version | awk '{print $3}')
    [ "$sha" = "${FAIL_SHA:-}" ] && sha=broken
    echo "$sha" > "$STATE/serving" ;;
  bootout) [ -f "$STATE/serving" ] || exit 3; rm -f "$STATE/serving" ;;
esac
EOF
cat > "$T/stub/curl" <<'EOF'
#!/bin/sh
out=""; url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) out=$2; shift 2 ;;
    -m|-w|-X|-H|--data-binary) shift 2 ;;
    -*) shift ;;
    *) url=$1; shift ;;
  esac
done
[ -f "$STATE/serving" ] || exit 7
sha=$(cat "$STATE/serving")
case "$url" in
  */health) printf '{"status":"ok","build":{"sha":"%s"}}' "$sha" ;;
  */status)
    if [ -f "$STATE/status.json" ]; then cat "$STATE/status.json"
    else printf '{"build":{"sha":"%s"},"nudge":{"enabled":true,"helper":"/h","error":null}}' "$sha"; fi ;;
  */send) printf '{"id":7,"queued_for":"orch","live_await":false}' > "$out"; printf 200 ;;
  *) exit 22 ;;
esac
EOF
printf '#!/bin/sh\necho "$*" >> "$STATE/lsof.log"\nexit 1\n' > "$T/stub/lsof"
printf '#!/bin/sh\nexit 0\n' > "$T/stub/sleep"
PATH="$T/stub:/usr/bin:/bin"
for s in launchctl lsof curl sleep; do
  chmod +x "$T/stub/$s"
  [ "$(command -v "$s")" = "$T/stub/$s" ] || { echo "FAIL the $s stub is not the one found; refusing to run" >&2; exit 1; }
done
ln -s "$T/stub/curl" "$T/nojq/curl"
for t in dirname readlink cat grep; do ln -s "$(command -v "$t")" "$T/nojq/$t"; done

pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s: %s\n' "$1" "$2"; }
check() { # check <name> <command...>
  name=$1; shift
  if "$@"; then ok "$name"; else bad "$name" "rc=${RC:-} out=${OUT:-} err=${ERR:-}"; fi
}
run() { OUT=$("$@" 2>"$T/err"); RC=$?; ERR=$(cat "$T/err"); }
for s in aaa bbb ccc; do
  printf '#!/bin/sh\necho "org-relay 1.0.0 %s clean"\n' "$s" > "$T/bin-$s"; chmod +x "$T/bin-$s"
done
N=0
new_box() { # a fresh HOME, checkout and daemon
  N=$((N + 1)); export HOME="$T/home$N"; CO="$T/checkout$N"
  mkdir -p "$HOME" "$CO"; cp "$SRC/relay-ctl" "$SRC/nudge-deliver" "$CO/"
  rm -f "$STATE/serving" "$STATE/status.json"
  L="$HOME/.local/libexec/org-relay"; CLI="$HOME/.local/bin/relay-ctl"
  PLIST="$HOME/Library/LaunchAgents/com.skylence.org-relay.plist"
}
inst() { run env ORG_RELAY_BIN="$T/bin-$1" "$SH" "$CO/relay-ctl" install-daemon; }
helper() { sed -n 's|.*<key>ORG_RELAY_NUDGE_HELPER</key><string>\(.*\)</string>.*|\1|p' "$PLIST"; }
current() { basename "$(readlink "$L/current")"; }
copied() { [ -f "$L/$1" ] && [ ! -L "$L/$1" ] && [ -x "$L/$1" ] && cmp -s "$CO/$1" "$L/$1"; }
points_at_copies() { [ "$(helper)" = "$L/nudge-deliver" ] && [ "$(readlink "$CLI")" = "$L/relay-ctl" ]; }
nothing_dangles() { [ -f "$(helper)" ] && { [ ! -L "$CLI" ] || [ -f "$CLI" ]; }; }
old_install() { # what an install from before the copies left behind
  mkdir -p "$L" "$HOME/.local/bin" "$HOME/Library/LaunchAgents"
  cp "$T/bin-aaa" "$L/org-relay-1.0.0+aaa"; ln -s "$L/org-relay-1.0.0+aaa" "$L/current"
  ln -s "$CO/relay-ctl" "$CLI"
  printf '<key>ORG_RELAY_NUDGE_HELPER</key><string>%s</string>\n' "$CO/nudge-deliver" > "$PLIST"
}
snapshot() {
  ls -A "$L"; readlink "$L/current"; readlink "$CLI"
  cat "$PLIST" "$L/relay-ctl" "$L/nudge-deliver"
}

# 1. a fresh install runs from its own copies
new_box; inst aaa
check "install succeeds" [ "$RC" -eq 0 ]
check "relay-ctl is copied, executable" copied relay-ctl
check "nudge-deliver is copied, executable" copied nudge-deliver
check "plist helper and CLI link point at the copies" points_at_copies
check "no temp file left, and only the slot matches org-relay-*" \
  [ "$(ls -A "$L" | tr '\n' ' ')" = "current nudge-deliver org-relay-1.0.0+aaa relay-ctl " ]

# the copies are moved into place, never written over, and always executable
new_box; inst aaa
ln "$L/relay-ctl" "$T/old-relay-ctl$N"; ln "$L/nudge-deliver" "$T/old-nudge$N"
echo '# newer' >> "$CO/relay-ctl"; echo '# newer' >> "$CO/nudge-deliver"; inst aaa
check "a reinstall leaves a running old relay-ctl its text" eval '! grep -q "^# newer" "$T/old-relay-ctl$N" && copied relay-ctl'
check "and nudge-deliver its text" eval '! grep -q "^# newer" "$T/old-nudge$N" && copied nudge-deliver'
new_box; chmod 644 "$CO/relay-ctl" "$CO/nudge-deliver"; inst aaa
check "sources at mode 644 give an executable relay-ctl" test -x "$L/relay-ctl"
check "and an executable nudge-deliver" test -x "$L/nudge-deliver"

# the README form, a bare script name, still stops an ad-hoc daemon first
new_box; rm -f "$STATE/lsof.log"
run env ORG_RELAY_BIN="$T/bin-aaa" sh -c 'cd "$1" && "$2" relay-ctl install-daemon' sh "$CO" "$SH"
check "sh relay-ctl install-daemon succeeds" [ "$RC" -eq 0 ]
check "and reaches the stop" test -s "$STATE/lsof.log"

# 2. the checkout goes; the command keeps working through the link
new_box; inst aaa; inst bbb; rm -rf "$CO"
run "$SH" "$CLI" status
check "checkout gone: status" [ "$RC" -eq 0 ]
run "$SH" "$CLI" send --to orch --kind job --body x
check "checkout gone: send" [ "$RC" -eq 0 ]
run "$SH" "$CLI" stop
check "checkout gone: stop" [ "$RC" -eq 0 -a ! -f "$STATE/serving" ]
run "$SH" "$CLI" start
check "checkout gone: start" [ "$RC" -eq 0 -a -f "$STATE/serving" ]
run "$SH" "$CLI" rollback
check "checkout gone: rollback" [ "$RC" -eq 0 -a "$(cat "$STATE/serving" 2>/dev/null)" = aaa ]
check "checkout gone: the helper file is in place" nothing_dangles

# 3. over an old install, then a second time in a row
new_box; old_install; inst bbb
check "an old install moves to the copies" points_at_copies
before=$(snapshot); inst bbb
check "a second install succeeds" [ "$RC" -eq 0 ]
check "and changes nothing" [ "$(snapshot)" = "$before" ]

# 4. link-cli, from the checkout and from the copy
new_box; run "$SH" "$CO/relay-ctl" link-cli
check "link-cli from a checkout copies both scripts" copied nudge-deliver
check "and links to the copy" [ "$(readlink "$CLI")" = "$L/relay-ctl" ]
echo '# newer' >> "$CO/relay-ctl"; run "$SH" "$CO/relay-ctl" link-cli
check "link-cli again refreshes the copy" copied relay-ctl
run "$SH" "$CLI" link-cli
check "link-cli from the copy succeeds" [ "$RC" -eq 0 ]
check "and leaves it linked to itself, intact" copied relay-ctl

# 5. the installed copy does not install or fetch
new_box; inst aaa; before=$(snapshot)
run env ORG_RELAY_BIN="$T/bin-bbb" "$SH" "$CLI" install-daemon
check "install-daemon from the copy exits 2" [ "$RC" -eq 2 ]
check "and names the fix" eval 'printf "%s" "$ERR" | grep -q "up-to-date plugin checkout"'
check "and changes nothing" [ "$(snapshot)" = "$before" ]
run env ORG_RELAY_BIN="$T/bin-bbb" "$SH" "$CLI" fetch
check "fetch from the copy exits 2" [ "$RC" -eq 2 ]

# 6. status and the nudge state
new_box; echo aaa > "$STATE/serving"
status_of() { printf '{"nudge":%s}' "$1" > "$STATE/status.json"; run "$SH" "$CO/relay-ctl" status; }
one_error_line() { [ "$RC" -ne 0 ] && [ "$(grep -c . "$T/err")" -eq 1 ] && grep -qF -- "$1" "$T/err"; }
quiet_ok() { [ "$RC" -eq 0 ] && [ -z "$ERR" ]; }
run "$SH" "$CO/relay-ctl" status
check "status with no copy prints the checkout's cli path" \
  eval 'printf "%s" "$OUT" | grep -qF "org-relay: cli $CO/relay-ctl "'
status_of '{"enabled":true,"helper":"/h","error":"helper exited 127"}'
check "nudge.error set: one error line, non-zero" one_error_line "helper exited 127"
check "and nothing is added to the daemon's text" \
  [ "$ERR" = "org-relay: ERROR: nudges are not delivered: helper exited 127" ]
status_of '{"enabled":true,"helper":"/h","error":"first\nsecond"}'
check "a two-line nudge.error stays on one line" one_error_line "first second"
status_of '{"enabled":true,"helper":null}'
check "older daemon, helper null: one error line, non-zero" one_error_line "nudge.helper is null"
check "and says what to run" one_error_line "run install-daemon from an up-to-date plugin checkout"
status_of '{"enabled":true,"helper":"/h"}'
check "older daemon with a helper: as before" quiet_ok
status_of '{"enabled":true,"helper":null,"error":null}'
check "nudge.error null: as before" quiet_ok
status_of '{"enabled":true,"helper":"/h","error":""}'
check "nudge.error empty: as before" quiet_ok
status_of '{"enabled":false,"helper":null,"error":"x"}'
check "nudge off: as before" quiet_ok
printf '{"nudge":{"enabled":true,"helper":null}}' > "$STATE/status.json"
run env PATH="$T/nojq" "$SH" "$CO/relay-ctl" status
check "without jq: says the nudge state was not checked, exit 0" \
  eval '[ "$RC" -eq 0 ] && printf "%s" "$OUT" | grep -q "nudge state not checked"'

# 7. a failed install puts the previous binary back and leaves nothing dangling
new_box; inst aaa; export FAIL_SHA=bbb; inst bbb; unset FAIL_SHA
check "failed verify exits 1" [ "$RC" -eq 1 ]
check "previous binary is back" [ "$(current)" = "org-relay-1.0.0+aaa" ]
rm -rf "$CO"
check "link and helper survive, checkout gone" nothing_dangles
new_box; old_install; export FAIL_SHA=bbb; inst bbb; unset FAIL_SHA
check "failed install over an old one: nothing dangles" nothing_dangles
# the old checkout is already gone: the state this install is meant to repair
new_box; old_install; rm -f "$L/current"; ln -s "$L/org-relay-1.0.0+aaa" "$L/current"
rm "$CLI"; ln -s "$T/gone/relay-ctl" "$CLI"
export FAIL_SHA=bbb; inst bbb; unset FAIL_SHA
check "failed install, old checkout gone: exits 1" [ "$RC" -eq 1 ]
check "and the link resolves to the copy" [ "$(readlink "$CLI")" = "$L/relay-ctl" -a -f "$CLI" ]
new_box; export FAIL_SHA=aaa; inst aaa; unset FAIL_SHA; rm -rf "$CO"
check "failed first install: the helper path exists" nothing_dangles
new_box; inst aaa; before=$(snapshot); rm -f "$CO/nudge-deliver"; inst ccc
check "a script that cannot be copied fails the install" [ "$RC" -ne 0 ]
check "before the daemon is touched" [ "$(current)" = "org-relay-1.0.0+aaa" -a "$(helper)" = "$L/nudge-deliver" ]

echo "relay-ctl install: $pass passed, $fail failed"
[ "$fail" = 0 ]
