#!/bin/zsh
# Try the test copy yourself, with four made-up screenshots. Your own Handful is off while you try and comes back when you press Return here.
set -e
cd "${0:A:h}"; ./test-copy.sh >/dev/null; D=$(mktemp -d); mkdir -p $D/saved
back() { pkill -f "Handful any chat.app/Contents/MacOS/Handful" || true; rm -rf "$D"; [[ -d ~/Applications/Handful.app ]] && open -g ~/Applications/Handful.app; echo "Your own Handful is back." }
trap back EXIT
for i in chart inv price err; do cat Demo/samples/$i.png > $D/saved/$i.png; sleep 0.2; done
pkill -x Handful || true; sleep 1
"build/test.noindex/Handful any chat.app/Contents/MacOS/Handful" --demo $D --try 2>/dev/null &
echo "Go to Claude, ChatGPT or Gemini, click in the message box, press Option S.
Pick three with A, S, D and press Return. It says: 3 copied. Press Command V. Do you see three pictures?
Do not send the message. Take the pictures out again.
For the settings: click the icon in the menu bar, then Settings. What you change there is only for this test copy.
Done? Press Return here."
read
