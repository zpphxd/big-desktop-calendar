#!/bin/bash
# Releases a new version of Big Desktop Calendar. Everyone's copy then updates itself (Sparkle).
#
#   ./release.sh 1.2.0    sets the version, builds for Apple silicon and Intel, notarizes, makes the
#                         disk image and signs it for Sparkle. Nothing is published yet.
#   ./release.sh publish  puts that build on GitHub, then pushes the update feed (site/appcast.xml).
#                         The website redeploys and apps pick the update up within a day.
#
# Before a release, write what's new in RELEASE_NOTES.md (Markdown). It's shown in the update
# window and on the GitHub release.
#
# Needs, all kept on this Mac:
#   a Developer ID Application certificate,
#   the "bigcal" notarytool profile:  xcrun notarytool store-credentials bigcal --apple-id … --team-id …
#   the Sparkle signing key:          Vendor/Sparkle/bin/generate_keys --account big-desktop-calendar
set -euo pipefail
cd "$(dirname "$0")"

NAME="Big Desktop Calendar"
APP="build/$NAME.app"
DMG="dist/Big-Desktop-Calendar.dmg"
# The same disk image under a second name, for Sparkle. GitHub counts downloads per file, so
# people downloading from the website and apps updating themselves are counted apart
# (tools/downloads.sh adds them up).
UPDATE_DMG="dist/Big-Desktop-Calendar-update.dmg"
FEED="site/appcast.xml"
REPO="zpphxd/big-desktop-calendar"
PROFILE="${NOTARY_PROFILE:-bigcal}"
KEY_ACCOUNT="big-desktop-calendar"
PB=/usr/libexec/PlistBuddy
version() { "$PB" -c "Print :CFBundleShortVersionString" Info.plist; }
build_number() { "$PB" -c "Print :CFBundleVersion" Info.plist; }

if [[ "${1:-}" == "publish" ]]; then
  V=$(version)
  [[ -f "$DMG" && -f "$UPDATE_DMG" && "$(cat dist/VERSION 2>/dev/null)" == "$V" ]] || { echo "No finished $V build in dist/. Run ./release.sh $V first."; exit 1; }
  if gh release view "v$V" --repo "$REPO" >/dev/null 2>&1; then echo "v$V is already on GitHub."; exit 1; fi
  if [[ -n "$(git status --porcelain -- . ':!Info.plist' ':!Widgets/Info.plist' ':!RELEASE_NOTES.md' ':!site/appcast.xml')" ]]; then
    echo "There are uncommitted changes besides the release files. Commit them (and rebuild) first."; exit 1
  fi

  # The version and its notes go up first, then the download, and only then the feed,
  # so no app is ever told about an update it can't download yet.
  git add Info.plist Widgets/Info.plist RELEASE_NOTES.md
  git diff --cached --quiet || git commit -q -m "chore(release): $V"
  git push -q origin HEAD
  gh release create "v$V" "$DMG" "$UPDATE_DMG" --repo "$REPO" --target "$(git rev-parse HEAD)" \
    --title "The Big Desktop Calendar $V" --notes-file RELEASE_NOTES.md
  git add "$FEED"
  git commit -q -m "chore(release): send $V to the update feed"
  git push -q origin HEAD
  echo "Published $V. The website redeploys with the new feed in a minute or so."
  exit 0
fi

NEW="${1:-}"
[[ "$NEW" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
SIGN_ID=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/{print $2; exit}')
[[ -n "$SIGN_ID" ]] || { echo "A Developer ID Application certificate is needed to make a release."; exit 1; }
[[ -s RELEASE_NOTES.md ]] || { echo "Write what's new in RELEASE_NOTES.md first."; exit 1; }

# The build number always goes up with a new version: it's what Sparkle compares.
if [[ "$NEW" != "$(version)" ]]; then
  B=$(( $(build_number) + 1 ))
  for plist in Info.plist Widgets/Info.plist; do
    "$PB" -c "Set :CFBundleShortVersionString $NEW" -c "Set :CFBundleVersion $B" "$plist"
  done
fi
V=$(version); B=$(build_number)
echo "Releasing $V (build $B)"
rm -f dist/VERSION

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

echo "Signing the update and writing the feed…"
cp "$DMG" "$UPDATE_DMG"
ENCLOSURE=$(Vendor/Sparkle/bin/sign_update --account "$KEY_ACCOUNT" "$DMG")   # sparkle:edSignature="…" length="…"
cat > "$FEED" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>The Big Desktop Calendar</title>
    <link>https://big-desktop-calendar.vercel.app/</link>
    <description>Updates for The Big Desktop Calendar.</description>
    <language>en</language>
    <item>
      <title>Version $V</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$B</sparkle:version>
      <sparkle:shortVersionString>$V</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[
$(cat RELEASE_NOTES.md)
]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/v$V/Big-Desktop-Calendar-update.dmg" $ENCLOSURE type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
echo "$V" > dist/VERSION
echo "Ready: $DMG ($V, build $B). Try it, then run ./release.sh publish"
