#!/bin/zsh
# Builds Handful.app into ./build. "./build.sh install" also puts it in ~/Applications and starts it.
set -e
cd "${0:A:h}"
# local.env (not in git) can hold your own SIGN="Apple Development: ..." and BUNDLE_ID=... . Without it the app gets a signature for this Mac only.
SIGN=-; BUNDLE_ID=; [[ -f local.env ]] && source ./local.env
A=build/Handful.app
rm -rf "$A"; mkdir -p "$A/Contents/MacOS"
MODE=-Onone; [[ "$1" == install || "$1" == final ]] && MODE=-O   # test builds are quick, the installed one is optimised. "final" makes that one without installing it, for livetest.sh
swiftc $MODE -swift-version 5 -target $(uname -m)-apple-macos15.4 Sources/*.swift -o "$A/Contents/MacOS/Handful"
cp Info.plist "$A/Contents/Info.plist"
[[ -n "$BUNDLE_ID" ]] && plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$A/Contents/Info.plist"
mkdir -p "$A/Contents/Resources"; cp Icon/Handful.icns "$A/Contents/Resources/"; cp -R Resources/ "$A/Contents/Resources/"   # the icon is drawn by Icon/make.swift, the rest is for the settings window
# With the same real signature every time macOS keeps the permission after a rebuild. With "-" you give it again.
codesign --force --sign "$SIGN" "$A"
if [[ "$1" == install ]]; then
  "$A/Contents/MacOS/Handful" --selftest > build/selftest.txt 2>/dev/null || { grep -v '^PASS' build/selftest.txt; echo "a check failed, nothing installed"; exit 1; }
  pkill -f "Applications/Handful.app/Contents/MacOS/Handful" || true
  mkdir -p ~/Applications; rm -rf ~/Applications/Handful.app; cp -R "$A" ~/Applications/; open -g ~/Applications/Handful.app
  rm -rf "$A"; echo "installed in ~/Applications"; exit      # one Handful in Spotlight, not two
fi
echo "built $A"
