#!/bin/zsh
# Makes the download for other people: dist/Handful.dmg, signed with a Developer ID and checked by Apple. It puts nothing online.
#   ./release.sh           needs in local.env: RELEASE_SIGN="Developer ID Application: ..."
#                          and once: xcrun notarytool store-credentials handful-notary --apple-id <mail> --team-id <team>
#   ./release.sh --trial   the same steps without Apple, to test this script. That file is not for other people.
set -e
cd "${0:A:h}"
fail() { print -u2 "Stopped: $1"; exit 1 }
TRIAL=; [[ "$1" == --trial ]] && TRIAL=1
RELEASE_SIGN=; [[ -f local.env ]] && source ./local.env
V=$(plutil -extract CFBundleShortVersionString raw Info.plist)
S=(--sign - ); [[ -n "$TRIAL" ]] || {
  [[ -n "$RELEASE_SIGN" ]] || fail 'no RELEASE_SIGN in local.env'
  security find-identity -v -p codesigning | grep -qF "$RELEASE_SIGN" || fail "this Mac has no certificate \"$RELEASE_SIGN\""
  [[ -z "$(git status --porcelain)" ]] || fail 'there are changes that are not committed'
  [[ -f "docs/releases/v$V.md" ]] || fail "no text for this version: docs/releases/v$V.md"
  ! git rev-parse -q --verify "refs/tags/v$V" >/dev/null || fail "v$V already exists, raise the version in Info.plist"
  S=(--sign "$RELEASE_SIGN" --timestamp)
}

# One app for Apple silicon and Intel
A=dist/Handful.app; rm -rf dist; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
for c in arm64 x86_64; do swiftc -O -swift-version 5 -target $c-apple-macos15.4 Sources/*.swift -o dist/$c & done; wait
[[ -f dist/arm64 && -f dist/x86_64 ]] || fail 'it does not build'
lipo -create dist/arm64 dist/x86_64 -output "$A/Contents/MacOS/Handful"; rm dist/arm64 dist/x86_64
cp Info.plist "$A/Contents/"; cp Icon/Handful.icns "$A/Contents/Resources/"; cp -R Resources/ "$A/Contents/Resources/"
codesign --force --options runtime $S "$A"; codesign --verify --strict "$A"
"$A/Contents/MacOS/Handful" --selftest 2>/dev/null | tail -1 | grep -qx 'ALL PASS' || fail 'the checks do not pass'

# A window with the app and the Applications folder, so it ends up in the right place
D=dist/window; mkdir $D; cp -R "$A" $D/; ln -s /Applications $D/Applications
hdiutil create -quiet -volname Handful -srcfolder $D -format UDZO dist/Handful.dmg; rm -rf $D "$A"      # no second Handful for macOS to find
codesign --force $S dist/Handful.dmg
if [[ -z "$TRIAL" ]]; then
  xcrun notarytool submit dist/Handful.dmg --keychain-profile handful-notary --wait | tee dist/apple.txt
  grep -q 'status: Accepted' dist/apple.txt || fail 'Apple did not accept it: xcrun notarytool log <id> --keychain-profile handful-notary'
  xcrun stapler staple dist/Handful.dmg
  spctl --assess --type open --context context:primary-signature -v dist/Handful.dmg
fi
print "\nHandful $V${TRIAL:+ (trial, not for other people)}: dist/Handful.dmg, $(( $(stat -f %z dist/Handful.dmg) / 1024 )) KB"
print "sha256 $(shasum -a 256 dist/Handful.dmg | cut -d' ' -f1)"
