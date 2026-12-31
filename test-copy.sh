#!/bin/zsh
# A test copy of this branch: own name, own id, not in Spotlight, never installed. ./test-copy.sh [--selftest | --render <folder>]
set -e
cd "${0:A:h}"; A="build/test.noindex/Handful any chat.app"; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
swiftc -Onone -swift-version 5 -target $(uname -m)-apple-macos15.4 Sources/*.swift -o "$A/Contents/MacOS/Handful"
cp Info.plist "$A/Contents/"; cp Icon/Handful.icns "$A/Contents/Resources/"; cp -R Resources/ "$A/Contents/Resources/"
plutil -replace CFBundleIdentifier -string io.github.dylanmo.handful.anychat-test "$A/Contents/Info.plist"; plutil -replace CFBundleName -string "Handful any chat" "$A/Contents/Info.plist"
codesign --force --sign - "$A" 2>/dev/null
[[ -n "$1" ]] && "$A/Contents/MacOS/Handful" "$@"
echo "$A"
