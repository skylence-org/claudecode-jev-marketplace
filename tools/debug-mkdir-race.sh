#!/bin/bash
# TEMPORARY (org-doctrine-0-1-11 bounce 2, removed before DONE): replay the
# build-slot.test.sh `concurrent` case with timestamps on the test side too,
# and an independent mkdir exclusivity probe.
ts() { date +%s.%N 2>/dev/null || date +%s; }
echo "mkdir is: $(command -v mkdir) $(mkdir --version 2>/dev/null | head -1)"; df -T /tmp 2>/dev/null | tail -1 || true
BS="$PWD/plugins/herdr-agent-org/scripts/build-slot"
for round in 1 2 3; do
  TMP=$(mktemp -d)
  export BUILD_SLOT_LOCK="$TMP/lock" BUILD_SLOT_MARKERS="$TMP/markers" CARGO_LOG="$TMP/cargo.log"
  mkdir -p "$BUILD_SLOT_MARKERS" "$TMP/bin"
  printf '#!/bin/sh\necho "cargo $* $(date +%%s.%%N) pid=$PPID" >>"$CARGO_LOG"\n' >"$TMP/bin/cargo"; chmod +x "$TMP/bin/cargo"
  PATH="$TMP/bin:$PATH"
  : >"$CARGO_LOG"
  mkdir "$BUILD_SLOT_LOCK"; sleep 300 & held=$!; echo "$held" >"$BUILD_SLOT_LOCK/pid"
  echo "$(ts) test: held=$held lock made"
  ( PS4='+ $(date +%s.%N) $$ ' sh -x "$BS" --worker-check --lane i58-c cargo check >/dev/null 2>"$TMP/c1.err" ) & c1=$!
  ( PS4='+ $(date +%s.%N) $$ ' sh -x "$BS" --worker-check --lane i58-c cargo check >/dev/null 2>"$TMP/c2.err" ) & c2=$!
  echo "$(ts) test: c1=$c1 c2=$c2 started"
  sleep 1
  echo "$(ts) test: rm lock (exists=$([ -d "$BUILD_SLOT_LOCK" ] && echo y || echo n))"
  rm -rf "$BUILD_SLOT_LOCK"; sleep 1
  echo "$(ts) test: kill held"
  kill "$held" 2>/dev/null; wait "$held" 2>/dev/null
  echo "$(ts) test: held reaped"
  wait "$c1"; r1=$?; wait "$c2"; r2=$?
  echo "$(ts) test: r1=$r1 r2=$r2 runs=$(grep -c '^cargo check' "$CARGO_LOG")"
  cat "$CARGO_LOG"
  for f in c1 c2; do echo "-- $f"; grep -E 'mkdir|echo [0-9]|-e /|rm -rf|sleep|kill' "$TMP/$f.err"; done
  rm -rf "$TMP"
done
