#!/bin/zsh
# Builds DockPeek for release and packages it as build/DockPeek.dmg:
# archive (Release) → export signed with Developer ID → DMG with an Applications link
# → sign the DMG → notarize and staple.
#
# Needs on this Mac: Xcode, XcodeGen, a "Developer ID Application" certificate of team
# 2567P974L9 in the keychain, and once a notarytool profile:
#   xcrun notarytool store-credentials DockPeek --apple-id <Apple-ID> --team-id 2567P974L9
# (asks for an app-specific password from account.apple.com).
#
# Usage: scripts/make-dmg.sh [--skip-notarize]
#   NOTARY_PROFILE  keychain profile for notarytool (default: DockPeek)
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID="2567P974L9"
NOTARY_PROFILE="${NOTARY_PROFILE:-DockPeek}"
NOTARIZE=1
[[ "${1:-}" == "--skip-notarize" ]] && NOTARIZE=0

BUILD_DIR="build"
ARCHIVE="$BUILD_DIR/DockPeek.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
STAGING="$BUILD_DIR/dmg"
DMG="$BUILD_DIR/DockPeek.dmg"

step() { print -P "%B▸ $1%b" }
fail() { print -u2 "✗ $1"; exit 1 }

command -v xcodegen >/dev/null || fail "XcodeGen fehlt: brew install xcodegen"

IDENTITY=$(security find-identity -v -p codesigning \
  | grep "Developer ID Application" | grep "($TEAM_ID)" | head -1 | awk '{print $2}')
[[ -n "$IDENTITY" ]] || fail "Kein „Developer ID Application“-Zertifikat für Team $TEAM_ID im Schlüsselbund.
  Xcode → Settings → Accounts → Team → Manage Certificates → + → Developer ID Application"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

step "Projekt generieren"
xcodegen generate --quiet

step "Archivieren (Release)"
xcodebuild archive \
  -project DockPeek.xcodeproj \
  -scheme DockPeek \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  -quiet

step "Mit Developer ID exportieren"
cat > "$BUILD_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist" \
  -allowProvisioningUpdates \
  -quiet

APP="$EXPORT_DIR/DockPeek.app"
[[ -d "$APP" ]] || fail "Export enthält keine DockPeek.app"
codesign --verify --deep --strict "$APP"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")

step "DMG bauen (Version $VERSION)"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/DockPeek.app"
ln -s /Applications "$STAGING/Applications"
hdiutil create -quiet -volname "DockPeek" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG"
codesign --sign "$IDENTITY" --timestamp "$DMG"

if (( NOTARIZE )); then
  step "Notarisieren (Profil „$NOTARY_PROFILE“, dauert meist 1–5 Minuten)"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple -q "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG"
else
  print "⚠ Nicht notarisiert: Gatekeeper blockt die App auf anderen Macs."
fi

print "✓ $DMG ($VERSION)"
shasum -a 256 "$DMG"
print "Release: auf github.com/iamginsley/DockPeek/releases/new ein Release v$VERSION anlegen und $DMG anhängen."
