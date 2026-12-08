#!/bin/bash
# Builds Red Alert as a real macOS app and installs it.
# Personal use only: not for sale or distribution (see README).
#   bash Tools/make-app.sh            build version 1.0 and install into /Applications
#   VERSION=0.3 bash Tools/make-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.3}"
# A new build number every time: macOS caches an app's Info.plist against its build number, so
# reusing one can leave the title screen showing an older version.
BUILD="$(date +%Y%m%d%H%M)"
NAME="Red Alert"
BUNDLE_ID="com.logie-irl.RedAlert"
OUT="dist/$NAME.app"

echo "▸ Building release $VERSION ($BUILD)…"
swift build -c release --product RedAlert
BIN="$(swift build -c release --show-bin-path)/RedAlert"

echo "▸ Assembling $OUT"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/RedAlert"

# App icon (original artwork, Tools/app/AppIcon-1024.png).
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Tools/app/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d Tools/app/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$OUT/Contents/Resources/AppIcon.icns"

cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>RedAlert</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.strategy-games</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHumanReadableCopyright</key><string>Personal use only. Not for sale or distribution. Red Alert: Space Fleet Warfare belongs to PSC Games and Richard Borg.</string>
</dict>
</plist>
PLIST

echo "▸ Signing (ad hoc, for this Mac only)"
codesign --force --deep --sign - "$OUT"

# Your own scenario files stay outside the app: copy them where the installed app looks.
SCEN="$HOME/Library/Application Support/RedAlert/Scenarios"
if [ -d LocalContent/Scenarios ]; then
  mkdir -p "$SCEN"
  cp -f LocalContent/Scenarios/*.json "$SCEN/" 2>/dev/null || true
  echo "▸ Scenarios copied to $SCEN"
fi

DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
# A copy that is still running would keep showing the old build, so close it first.
if pgrep -x RedAlert >/dev/null 2>&1; then
  echo "▸ Closing the running game"
  osascript -e 'tell application "Red Alert" to quit' >/dev/null 2>&1 || true
  sleep 2
  pkill -x RedAlert >/dev/null 2>&1 || true
fi
rm -rf "$DEST/$NAME.app"
cp -R "$OUT" "$DEST/"
touch "$DEST/$NAME.app"
# Tell macOS to read the new Info.plist now, not from its cache.
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$LSREG" ] && "$LSREG" -f "$DEST/$NAME.app" >/dev/null 2>&1 || true
echo "✓ Installed $DEST/$NAME.app (version $VERSION, build $BUILD)"
open "$DEST/$NAME.app"
