#!/bin/zsh
# Builds TrackEdge.app into ./build with nothing but the Swift compiler
# that comes with Xcode or the Command Line Tools.
#
#   ./build.sh             build for this Mac
#   ./build.sh --install   build, copy to ~/Applications and launch
#   ./build.sh --release   universal (Apple Silicon + Intel) build, a zip and a DMG in ./dist
#
# Signing: uses the identity in $SIGN_IDENTITY, else a certificate named
# "TrackEdge Signing" if your keychain has one, else ad-hoc. A stable
# identity keeps macOS's Accessibility permission across rebuilds; with
# ad-hoc signing macOS treats every build as a new app.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=2.1.6
BUILD_NUMBER=10
MIN_MACOS=14.0
MODE="${1:-}"

# Builds live in build.noindex (Spotlight and Launchpad skip ".noindex"
# folders), so a test build never shows up next to the installed app.
# "build" is a link to it, so every build/... path still works.
if [ -d build ] && [ ! -L build ]; then rm -rf build.noindex; mv build build.noindex; fi
mkdir -p build.noindex
[ -L build ] || ln -s build.noindex build
# Pop-up menus show only the chosen item on recent macOS (Ayan saw "empty
# drop-downs" twice). Choices are tiles or segments; refuse menus outright.
python3 tools/check_pickers.py || exit 1
APP=build/TrackEdge.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R Resources/Clicks "$APP/Contents/Resources/"

FRAMEWORKS=(-framework AppKit -framework SwiftUI -framework CoreAudio -framework AudioToolbox
            -framework IOKit -framework ServiceManagement -framework ApplicationServices -framework ScreenCaptureKit)

compile() {  # arch, output
  swiftc -O -swift-version 5 -target "$1-apple-macos$MIN_MACOS" "${FRAMEWORKS[@]}" Sources/*.swift -o "$2"
}

if [[ "$MODE" == "--release" ]]; then
  compile arm64 build/TrackEdge-arm64
  compile x86_64 build/TrackEdge-x86_64
  lipo -create build/TrackEdge-arm64 build/TrackEdge-x86_64 -output "$APP/Contents/MacOS/TrackEdge"
  rm build/TrackEdge-arm64 build/TrackEdge-x86_64
else
  compile "$(uname -m)" "$APP/Contents/MacOS/TrackEdge"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>dev.ayandas.trackedge</string>
  <key>CFBundleName</key><string>TrackEdge</string>
  <key>CFBundleDisplayName</key><string>TrackEdge</string>
  <key>CFBundleExecutable</key><string>TrackEdge</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSAppleEventsUsageDescription</key><string>TrackEdge asks your browser which tab is in front, so a flick can take you back to the tab you just left.</string>
  <key>NSHumanReadableCopyright</key><string>MIT License. TrackEdge contributors.</string>
</dict>
</plist>
PLIST

# App icon, drawn by the app itself.
ICONSET=build/AppIcon.iconset
rm -rf "$ICONSET"
"$APP/Contents/MacOS/TrackEdge" --make-iconset "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]] && security find-identity -p codesigning 2>/dev/null | grep -q "\"TrackEdge Signing\""; then
  IDENTITY="TrackEdge Signing"
fi
codesign --force --sign "${IDENTITY:--}" --identifier dev.ayandas.trackedge "$APP"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/TrackEdge"), signed: ${IDENTITY:-ad-hoc})"

case "$MODE" in
  --install)
    pkill -x TrackEdge 2>/dev/null || true
    mkdir -p ~/Applications
    rm -rf ~/Applications/TrackEdge.app
    cp -R "$APP" ~/Applications/
    open -g ~/Applications/TrackEdge.app   # -g: start in the background, keep focus where it is
    echo "Installed to ~/Applications/TrackEdge.app and launched"
    ;;
  --release)
    mkdir -p dist
    ZIP="dist/TrackEdge-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    shasum -a 256 "$ZIP" | tee "$ZIP.sha256"
    # Drag-to-Applications disk image: the app and a link to /Applications.
    DMG="dist/TrackEdge-$VERSION.dmg"
    STAGE=build/dmg
    rm -rf "$STAGE" "$DMG"
    mkdir -p "$STAGE"
    ditto "$APP" "$STAGE/TrackEdge.app"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -volname "TrackEdge $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
    rm -rf "$STAGE"
    shasum -a 256 "$DMG" | tee "$DMG.sha256"
    # Unversioned copies, so releases/latest/download/TrackEdge.dmg (and .zip) always work.
    cp "$DMG" dist/TrackEdge.dmg; cp "$ZIP" dist/TrackEdge.zip
    ;;
esac
