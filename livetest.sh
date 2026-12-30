#!/bin/zsh
# Waits (up to 2 hours) for a quiet moment with T3 in front and no microphone in use, then tests the installed Handful once. The running Handful is stopped for it and started again.
# ./livetest.sh <folder for pictures> [seconds of quiet, normally 45] [esc: only the Esc key, new: only boxes, ⌥⇧S from another app, ⌥X and ⌥⇧X] [often: ⌥X eight times]
# APP=<path to another Handful.app> tests that one, for example a new build before it is installed.
cd "${0:A:h}"; O=${1:-build/live}; Q=${2:-45}; REAL=~/Applications/Handful.app; A=${APP:-$REAL}; mkdir -p "$O" build
swiftc -Onone -swift-version 5 -target $(uname -m)-apple-macos15.4 $(ls Sources/*.swift | grep -v main.swift) LiveTest/main.swift -o build/livetest 2>/dev/null || { echo 'does not build'; exit 1; }
idle() { ioreg -c IOHIDSystem | awk '/HIDIdleTime/{print int($NF/1e9);exit}' }
front() { lsappinfo info -only bundleid "$(lsappinfo front)" | grep -q com.t3tools.t3code }
locked() { ioreg -n Root -d1 | grep -q '"CGSSessionScreenIsLocked"=Yes' }
allowed() { rm -f build/status.txt; open -n -g "$A" --args --status "$PWD/build/status.txt"; sleep 1.5; grep -q "T3: true" build/status.txt }
busy() { (( $(sysctl -n vm.loadavg | awk '{print int($2)}') > 60 )) }      # above this an app answers so late that a test says nothing
LOCK=/tmp/handful-screen.lock   # one test at a time for the whole Mac, also from another copy of this project (any.sh)
take() { mkdir $LOCK 2>/dev/null && echo $$ > $LOCK/pid && return 0; local p=$(cat $LOCK/pid 2>/dev/null); [[ -n "$p" ]] && ! kill -0 $p 2>/dev/null && rm -r $LOCK; return 1 }
trap '[[ "$(cat $LOCK/pid 2>/dev/null)" == $$ ]] && rm -r $LOCK' EXIT; trap 'exit 1' INT TERM
for i in {1..3000}; do
  [[ -n "$UNTIL" ]] && (( $(date +%s) > UNTIL )) && break      # so that a time limit never ends a test halfway
  if [ $(idle) -ge $Q ] && front && ! locked && ! busy && build/livetest --mic >/dev/null && take; then
    if allowed; then echo "== $(date +%T)"; pkill -f "Applications/Handful.app/Contents/MacOS/Handful"; sleep 0.5; build/livetest "$O" "$A" ${@:3}; K=$?; sleep 0.5; open -g "$REAL"; exit $K; fi
    sleep 5
  fi
  sleep 2
done
echo "no quiet moment with T3 in front and the permission on, nothing tested"
