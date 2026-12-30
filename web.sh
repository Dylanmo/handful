#!/bin/zsh
# A chat app in a browser: gemini.google.com, signed out, in a test browser with a clipboard of its own. No screen, no permission, your clipboard stays yours.
# ./web.sh [chrome|safari]      STEPS=engine,gemini chooses the parts in Chrome. PW_CHROME=<Chrome for Testing>
# Only Chrome for Testing, never the real Chrome, and no more test browsers than the Mac can take.
cd "${0:A:h}"; W=$PWD/build/web; C=${PW_CHROME:-$HOME/.claude/tools/Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing}
mkdir -p $W; rm -rf $W/profile
swiftc -Onone -swift-version 5 -target $(uname -m)-apple-macos15.4 $(ls Sources/*.swift | grep -v main.swift) LiveTest/web/main.swift -o $W/put 2>$W/put.err || { grep error: $W/put.err; exit 1; }
[[ -f $W/pics/over100mb.png ]] || $W/put samples $W/pics || exit 1
if [[ $1 == safari ]]; then
  swiftc -Onone -swift-version 5 LiveTest/web/safari/main.swift -o $W/safari 2>$W/safari.err || { grep error: $W/safari.err; exit 1; }
  exec $W/safari $W LiveTest/web/look.js
fi
clang -fobjc-arc -dynamiclib -framework AppKit LiveTest/web/board.m -o $W/board.dylib || exit 1
# At most 8 test browsers on the whole Mac by day, 5 from 23:30 to 08:30. Waits up to half an hour.
running() { ps -axo command= | grep -E '^/([^ ]| [^-])*/((chrome-headless-shell|Google Chrome for Testing)( -|$)|(Google Chrome|Chromium) .*--headless)' | grep -v -e '--type=' | wc -l | tr -d ' ' }
most() { local t=$(date +%H%M); (( 10#$t >= 2330 || 10#$t < 830 )) && echo 5 || echo 8 }
for i in {1..180}; do (( $(running) < $(most) )) && break; (( i == 1 )) && echo "$(running) test browsers run, the most is $(most): waiting"; sleep 10; done
(( $(running) < $(most) )) || { echo "still too many test browsers, nothing tested"; exit 3; }
node LiveTest/web/chrome.mjs "$C" $W
