#!/bin/bash
# Builds Big Desktop Calendar.app (with its widget and the Sparkle updater inside).
#   ./build.sh            build for this Mac
#   ./build.sh install    build, then install to ~/Applications
#   ./build.sh universal  build for Apple silicon and Intel, with secure timestamps (used by release.sh)
set -euo pipefail
cd "$(dirname "$0")"

MODE="${1:-}"
NAME="Big Desktop Calendar"
APP="build/$NAME.app"
APPEX="$APP/Contents/PlugIns/BigDesktopCalendarWidgets.appex"

# Sparkle (https://sparkle-project.org) keeps the app up to date. It's fetched once from its
# official release and checked against a known checksum; it isn't kept in the repository.
SPARKLE_VERSION=2.10.1
SPARKLE_SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
SPARKLE=Vendor/Sparkle
if [[ "$(cat "$SPARKLE/VERSION" 2>/dev/null)" != "$SPARKLE_VERSION" ]]; then
  echo "Fetching Sparkle $SPARKLE_VERSION…"
  rm -rf "$SPARKLE" && mkdir -p "$SPARKLE"
  TMP=$(mktemp -d)
  curl -fsSL -o "$TMP/sparkle.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
  echo "$SPARKLE_SHA256  $TMP/sparkle.tar.xz" | shasum -a 256 -c - >/dev/null \
    || { echo "The Sparkle download didn't match its checksum, so it wasn't used."; rm -rf "$TMP" "$SPARKLE"; exit 1; }
  tar -xJf "$TMP/sparkle.tar.xz" -C "$SPARKLE" Sparkle.framework bin
  rm -rf "$TMP"
  echo "$SPARKLE_VERSION" > "$SPARKLE/VERSION"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks" "$APPEX/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Widgets/Info.plist "$APPEX/Contents/Info.plist"
ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"

compile() {   # compile <arch-or-empty> <app binary> <widget binary>
  local target=()
  [[ -n "$1" ]] && target=(-target "$1-apple-macos14.0")
  swiftc -O -parse-as-library ${target[@]+"${target[@]}"} -F "$SPARKLE" -framework Sparkle \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks Sources/*.swift -o "$2"
  swiftc -O -parse-as-library -application-extension -module-name BigDesktopCalendarWidgets ${target[@]+"${target[@]}"} Widgets/*.swift -o "$3"
}

if [[ "$MODE" == "universal" ]]; then
  for arch in arm64 x86_64; do
    mkdir -p "build/$arch"
    compile "$arch" "build/$arch/app" "build/$arch/widget"
  done
  lipo -create build/arm64/app build/x86_64/app -output "$APP/Contents/MacOS/BigDesktopCalendar"
  lipo -create build/arm64/widget build/x86_64/widget -output "$APPEX/Contents/MacOS/BigDesktopCalendarWidgets"
else
  compile "" "$APP/Contents/MacOS/BigDesktopCalendar" "$APPEX/Contents/MacOS/BigDesktopCalendarWidgets"
fi

# Signed with a Developer ID (the widget gallery and Gatekeeper need it) and the hardened runtime.
SIGN_ID=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/{print $2; exit}')
STAMP=(--timestamp=none)
[[ "$MODE" == "universal" ]] && STAMP=(--timestamp)
if [[ -z "$SIGN_ID" ]]; then
  echo "No Developer ID certificate found: signing locally (no widget, and other Macs will warn)."
  SIGN_ID="-"; STAMP=()
fi
sign() { codesign --force --sign "$SIGN_ID" ${STAMP[@]+"${STAMP[@]}"} --options runtime "$@"; }

# Sparkle's helpers first, inside out, as its documentation asks.
FW="$APP/Contents/Frameworks/Sparkle.framework"
sign "$FW/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$FW/Versions/B/XPCServices/Downloader.xpc"
sign "$FW/Versions/B/Autoupdate"
sign "$FW/Versions/B/Updater.app"
sign "$FW"
sign --entitlements Widgets/Widgets.entitlements "$APPEX"
sign --entitlements BigDesktopCalendar.entitlements "$APP"
echo "Built $APP"

if [[ "$MODE" == "install" ]]; then
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Big Calendar.app"   # the app's old name
  rm -rf "$HOME/Applications/$NAME.app"
  ditto "$APP" "$HOME/Applications/$NAME.app"
  "$LSREGISTER" -u "$APP" 2>/dev/null || true   # only the installed copy should offer the widget
  "$LSREGISTER" -f "$HOME/Applications/$NAME.app"
  echo "Installed to ~/Applications/$NAME.app"
fi
