#!/bin/sh
# relay-ctl fetch: download + checksum verify of the pinned prebuilt binary.
# A stub curl serves a fake asset and SHA256SUMS from $T/srv, so no network.
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
# relay-ctl prefers a herdr-agent-org plugin binary under ~/.claude; keep the
# real one on this box out of reach so the stubbed download path is tested.
mkdir -p "$T/home"; export HOME="$T/home"
trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }

# A copy of the plugin dir, so bin/ lands in the temp tree.
mkdir -p "$T/plugin" "$T/stub" "$T/srv"
cp "$HERE/relay-ctl" "$HERE/nudge-deliver" "$T/plugin/"
CTL="$T/plugin/relay-ctl"
VER=$(sed -n 's/^RELAY_VERSION=//p' "$CTL")

case "$(uname -s)" in Darwin) os=darwin ;; *) os=linux ;; esac
case "$(uname -m)" in arm64|aarch64) arch=arm64 ;; *) arch=x64 ;; esac
ASSET="org-relay-$os-$arch"
printf '#!/bin/sh\necho "org-relay %s abc123def456 clean"\n' "$VER" > "$T/srv/$ASSET"
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'; else shasum -a 256 "$1" | awk '{print $1}'; fi; }

# Stub curl: `-o FILE URL` copies $T/srv/<basename URL> to FILE, or fails
# when CURL_FAIL is set.
cat > "$T/stub/curl" <<'EOF'
#!/bin/sh
out=""; url=""
while [ $# -gt 0 ]; do
  case "$1" in -o) out=$2; shift 2 ;; -m) shift 2 ;; -*) shift ;; *) url=$1; shift ;; esac
done
[ -n "${CURL_FAIL:-}" ] && exit 22
src="$SRV/$(basename "$url")"
[ -f "$src" ] || exit 22
cp "$src" "$out"
EOF
chmod +x "$T/stub/curl"
export PATH="$T/stub:$PATH" SRV="$T/srv"
BIN="$T/plugin/bin/org-relay-$VER"

# 1. good checksum: installs the versioned, executable file and runs it.
echo "$(sha "$T/srv/$ASSET")  $ASSET" > "$T/srv/SHA256SUMS"
OUT=$(sh "$CTL" fetch 2>&1); RC=$?
if [ $RC -eq 0 ] && [ -x "$BIN" ] && echo "$OUT" | grep -q "org-relay $VER abc123def456 clean"; then ok "good checksum installs bin/org-relay-$VER"; else bad "good checksum" "rc=$RC out=$OUT"; fi

# 2. already present: no download (curl would fail).
OUT=$(CURL_FAIL=1 sh "$CTL" fetch 2>&1); RC=$?
[ $RC -eq 0 ] && ok "present binary is reused, no download" || bad "reuse" "rc=$RC out=$OUT"
rm -f "$BIN"

# 3. bad checksum: exit 1, nothing installed, no temp files left.
echo "0000000000000000000000000000000000000000000000000000000000000000  $ASSET" > "$T/srv/SHA256SUMS"
OUT=$(sh "$CTL" fetch 2>&1); RC=$?
left=$(ls -A "$T/plugin/bin" 2>/dev/null)
if [ $RC -eq 1 ] && [ ! -e "$BIN" ] && [ -z "$left" ] && echo "$OUT" | grep -q 'CHECKSUM MISMATCH'; then ok "bad checksum refused, nothing left"; else bad "bad checksum" "rc=$RC left=$left out=$OUT"; fi

# 4. download failure: exit 1, no temp files.
OUT=$(CURL_FAIL=1 sh "$CTL" fetch 2>&1); RC=$?
left=$(ls -A "$T/plugin/bin" 2>/dev/null)
if [ $RC -eq 1 ] && [ -z "$left" ] && echo "$OUT" | grep -q 'download failed'; then ok "curl failure leaves nothing"; else bad "curl failure" "rc=$RC left=$left out=$OUT"; fi

# 5. ORG_RELAY_BIN pointing nowhere: error, no download attempted.
OUT=$(ORG_RELAY_BIN="$T/nope" sh "$CTL" fetch 2>&1); RC=$?
if [ $RC -eq 1 ] && echo "$OUT" | grep -q 'ORG_RELAY_BIN' && ! echo "$OUT" | grep -q downloading; then ok "bad ORG_RELAY_BIN errors without fetching"; else bad "ORG_RELAY_BIN" "rc=$RC out=$OUT"; fi

# 6. run with a failed fetch exits instead of exec'ing an empty path.
OUT=$(CURL_FAIL=1 HOME="$T/home" ORG_RELAY_PORT=7469 sh "$CTL" run 2>&1); RC=$?
[ $RC -eq 1 ] && ok "run stops on a failed fetch" || bad "run guard" "rc=$RC out=$OUT"

[ $fail -eq 0 ] && echo "relay_ctl_fetch: all passed" || exit 1
