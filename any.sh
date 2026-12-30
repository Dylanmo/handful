#!/bin/zsh
# Tests a test copy of Handful in another real chat app. It waits (up to 9 hours) for a quiet Mac, then borrows the screen for about a minute.
# ./any.sh <claude|chatgpt|gemini> <folder for pictures> [seconds of quiet, normally 180] [probe: also print what the message box is made of]
#
# The rules, for everybody who adds a step:
#   Never Return, never a click on Send. Nothing may be sent.   Only made-up samples, only in a new chat, and out again afterwards.
#   Something already in the message box? Leave it, stop.        Look only in the message box and its card: no chats, no titles, no sidebar.
#   No key while a microphone is in use, or while someone works. One test at a time for the whole Mac: the lock below. Do not work around any of these.
#   No permission is given or changed here. The test copy has no OK for other apps, so it copies and the test presses ⌘V.
cd "${0:A:h}"; T=$1; O=${2:-build/any-$1}; Q=${3:-180}; LOCK=/tmp/handful-screen.lock; REAL=~/Applications/Handful.app; COPY="$PWD/build/test.noindex/Handful any chat.app"; mkdir -p "$O" build
./test-copy.sh >/dev/null || exit 1
swiftc -Onone -swift-version 5 -target $(uname -m)-apple-macos15.4 $(ls Sources/*.swift | grep -v main.swift) LiveTest/any/main.swift -o build/any 2>build/any.err || { grep error: build/any.err; exit 1; }
idle() { ioreg -c IOHIDSystem | awk '/HIDIdleTime/{print int($NF/1e9);exit}' }
locked() { ioreg -n Root -d1 | grep -q '"CGSSessionScreenIsLocked"=Yes' }
watching() { pmset -g assertions | grep -qE '^ *PreventUserIdleDisplaySleep +1' }      # a film or a call: someone looks at the screen without touching anything
take() { mkdir $LOCK 2>/dev/null && echo $$ > $LOCK/pid && return 0; local p=$(cat $LOCK/pid 2>/dev/null); [[ -n "$p" ]] && ! kill -0 $p 2>/dev/null && rm -r $LOCK; return 1 }
back() { [[ "$(cat $LOCK/pid 2>/dev/null)" == $$ ]] && { pkill -f "$COPY/Contents/MacOS/Handful"; pgrep -x Handful >/dev/null || open -g "$REAL"; rm -r $LOCK; } }
trap back EXIT; trap 'exit 1' INT TERM
for i in {1..6500}; do
  if (( $(idle) >= Q )) && ! locked && ! watching && build/any --mic && take; then
    if (( $(idle) >= Q )); then echo "== $(date +%T) $T"; pkill -x Handful; sleep 1; build/any $T "$O" "$COPY" ${@:4}; exit $?; fi
    rm -r $LOCK
  fi
  sleep 5
done
echo "no quiet moment, nothing tested"; exit 3
