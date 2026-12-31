#!/bin/zsh
# Builds Widiko.app with only the Command Line Tools (no Xcode required).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="0.4.0"
BUILD="8"

# For Apple Silicon and Intel when possible, otherwise only for this Mac.
UNIVERSAL=(--arch arm64 --arch x86_64)
if swift build -c release "${UNIVERSAL[@]}"; then
  BINARY="$(swift build -c release "${UNIVERSAL[@]}" --show-bin-path)/Widiko"
else
  echo "Universal build unavailable; building for this Mac only." >&2
  swift build -c release
  BINARY="$(swift build -c release --show-bin-path)/Widiko"
fi
echo "Architectures: $(lipo -archs "$BINARY")"

if [ ! -f Resources/AppIcon.icns ]; then
  mkdir -p .build/icon.iconset Resources
  swift Scripts/build-icon.swift .build/icon.iconset
  iconutil -c icns .build/icon.iconset -o Resources/AppIcon.icns
fi

# Put together outside the project: macOS adds file attributes to apps in
# Documents, which makes signing fail.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/Widiko.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/Widiko"
strip -S -x "$APP/Contents/MacOS/Widiko"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# The fonts with their licences.
cp -R Resources/Fonts "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Widiko</string>
  <key>CFBundleDisplayName</key><string>Widiko</string>
  <key>CFBundleIdentifier</key><string>io.github.catelixs.widiko</string>
  <key>CFBundleExecutable</key><string>Widiko</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>nl</string></array>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>CFBundleDocumentTypes</key>
  <array><dict>
    <key>CFBundleTypeName</key><string>Widiko desktop</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Owner</string>
    <key>LSItemContentTypes</key><array><string>io.github.catelixs.widiko.desktop</string></array>
  </dict></array>
  <key>UTExportedTypeDeclarations</key>
  <array><dict>
    <key>UTTypeIdentifier</key><string>io.github.catelixs.widiko.desktop</string>
    <key>UTTypeDescription</key><string>Widiko desktop</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string></array>
    <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>widiko</string></array></dict>
  </dict></array>
  <key>NSCalendarsUsageDescription</key><string>To show your appointments in a widget. They stay on your Mac.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>To show your appointments in a widget. They stay on your Mac.</string>
  <key>NSAppleEventsUsageDescription</key><string>To play, pause and skip songs with the buttons in a music widget.</string>
  <key>NSRemindersUsageDescription</key><string>To show your reminders in a widget. They stay on your Mac.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>To show your reminders in a widget. They stay on your Mac.</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

mkdir -p "$APP/Contents/Resources/en.lproj" "$APP/Contents/Resources/nl.lproj"
echo '/* The texts in Info.plist are English. */' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"
cat > "$APP/Contents/Resources/nl.lproj/InfoPlist.strings" << 'STRINGS'
"NSCalendarsUsageDescription" = "Om je afspraken in een widget te tonen. Ze blijven op je Mac.";
"NSCalendarsFullAccessUsageDescription" = "Om je afspraken in een widget te tonen. Ze blijven op je Mac.";
"NSAppleEventsUsageDescription" = "Om nummers af te spelen, te pauzeren en over te slaan met de knoppen in een muziekwidget.";
"NSRemindersUsageDescription" = "Om je herinneringen in een widget te tonen. Ze blijven op je Mac.";
"NSRemindersFullAccessUsageDescription" = "Om je herinneringen in een widget te tonen. Ze blijven op je Mac.";
STRINGS

xattr -cr "$APP"
# The stricter rules of macOS (hardened runtime): no other program can load its own code in Widiko and use its permissions.
# They ask to say what Widiko may ask permission for.
RIGHTS="$WORK/rights.plist"
cat > "$RIGHTS" << 'RIGHTS_PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.automation.apple-events</key><true/>
  <key>com.apple.security.personal-information.calendars</key><true/>
</dict></plist>
RIGHTS_PLIST
# With an Apple Developer account: SIGN_IDENTITY="Developer ID Application: …"
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --entitlements "$RIGHTS" --sign "$SIGN_IDENTITY" "$APP"
else
  # The one certificate of the Catelixs family in this Mac's keychain, so macOS remembers permissions across updates.
  OWN="$(security find-identity -p codesigning 2>/dev/null | awk '/"Catelixs Self-Signed"/ { print $2; exit }' || true)"
  if [ -z "$OWN" ]; then echo "Note: no \"Catelixs Self-Signed\" certificate, so ad hoc signed." >&2; fi
  codesign --force --options runtime --entitlements "$RIGHTS" --sign "${OWN:--}" "$APP"
fi
codesign --verify --strict "$APP"
if grep -rqaF "$HOME" "$APP"; then
  echo "Stopped: the app contains the path of your home folder." >&2
  exit 1
fi
rm -rf "$ROOT/.build/Widiko.app"
ditto "$APP" "$ROOT/.build/Widiko.app"
echo "Built $ROOT/.build/Widiko.app"
