#!/bin/bash
# Makes dist/Big-Desktop-Calendar.dmg: a universal, signed build, notarized by Apple and stapled.
# Notarizing uses the "bigcal" keychain profile:
#   xcrun notarytool store-credentials bigcal --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
set -euo pipefail
cd "$(dirname "$0")"

NAME="Big Desktop Calendar"
APP="build/$NAME.app"
DMG="dist/Big-Desktop-Calendar.dmg"
PROFILE="${NOTARY_PROFILE:-bigcal}"
SIGN_ID=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/{print $2; exit}')
[[ -n "$SIGN_ID" ]] || { echo "A Developer ID Application certificate is needed to make a release."; exit 1; }

./build.sh universal

echo "Notarizing the app…"
rm -f build/app.zip
ditto -c -k --keepParent "$APP" build/app.zip
xcrun notarytool submit build/app.zip --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"

echo "Making the disk image…"
rm -rf build/dmg && mkdir -p build/dmg dist
ditto "$APP" "build/dmg/$NAME.app"
ln -s /Applications build/dmg/Applications
rm -f "$DMG"
hdiutil create -volname "$NAME" -srcfolder build/dmg -ov -format UDZO "$DMG" >/dev/null
codesign --force --sign "$SIGN_ID" --timestamp "$DMG"

echo "Notarizing the disk image…"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl -a -t open --context context:primary-signature -v "$DMG"
echo "Ready: $DMG"
