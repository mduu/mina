#!/usr/bin/env bash
# Builds a signed, notarized Mina.dmg for installing on other Macs (Developer ID, outside the App Store).
#
#   scripts/release.sh                 # archive, sign, notarize, staple → .build/release/Mina-<version>.dmg
#   SKIP_NOTARIZE=1 scripts/release.sh # signed only (other Macs: right-click → Open the first time)
#
# One-time setup for notarization (stores an app-specific password in the Keychain):
#   xcrun notarytool store-credentials mina-notary --apple-id <apple-id> --team-id UYT5K989XD
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID="UYT5K989XD"
# The notary credentials are per Apple ID and team, not per app: Sylvra's profile works too. Each profile is tried
# when notarizing (not checked up front: a check that fails once, for example offline, picked the wrong one).
PROFILES=("${NOTARY_PROFILE:-mina-notary}" sylvra-notary)
OUT=".build/release"
ARCHIVE="$OUT/Mina.xcarchive"

rm -rf "$OUT"
mkdir -p "$OUT"

echo "▸ Archiving (Release)…"
xcodebuild -project Mina.xcodeproj -scheme Mina -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" -skipPackagePluginValidation archive -quiet

cat > "$OUT/ExportOptions.plist" <<PLIST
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

echo "▸ Exporting with Developer ID…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates -quiet
APP="$OUT/export/Mina.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$APP/Contents/Info.plist")
DMG="$OUT/Mina-$VERSION.dmg"

# The `mina` command line tool (CLI, `mina mcp`, `mina hook`) ships in Contents/Helpers — not Contents/MacOS,
# where `mina` would replace the app's `Mina` binary on a case-insensitive volume. It is signed like the app
# (Developer ID, hardened runtime); the app is re-signed to seal it, keeping its entitlements, flags and designated
# requirement. The background helper (Contents/MacOS/MinaHelper) is built and signed by Xcode with the app.
echo "▸ Adding the command line tool…"
swift build --package-path Packages/MinaKit -c release --product mina --arch arm64 --arch x86_64 -q
TOOL="$(swift build --package-path Packages/MinaKit -c release --product mina --arch arm64 --arch x86_64 --show-bin-path)/mina"
mkdir -p "$APP/Contents/Helpers"
cp "$TOOL" "$APP/Contents/Helpers/mina"
codesign --force --sign "Developer ID Application" --options runtime --timestamp "$APP/Contents/Helpers/mina"
codesign --force --sign "Developer ID Application" --options runtime --timestamp \
  --preserve-metadata=entitlements,requirements,flags "$APP"

codesign --verify --deep --strict "$APP"
echo "▸ Signed: $(codesign -dvv "$APP" 2>&1 | grep '^Authority=' | head -1)"

echo "▸ Creating DMG…"
scripts/dmg/make-dmg.sh "$APP" "$DMG" "Mina $VERSION"
codesign --sign "Developer ID Application" --timestamp "$DMG"

if [[ "${SKIP_NOTARIZE:-0}" == "1" ]]; then
  echo "⚠️  Not notarized (SKIP_NOTARIZE=1). On other Macs: right-click Mina → Open the first time."
else
  echo "▸ Notarizing (a few minutes)…"
  NOTARIZED=0
  for PROFILE in "${PROFILES[@]}"; do
    LOG=$(xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait 2>&1) || true
    echo "$LOG"
    if grep -q "No Keychain password item found" <<<"$LOG"; then
      echo "▸ No notary profile $PROFILE, trying the next one…"
      continue
    fi
    grep -q "status: Accepted" <<<"$LOG" && NOTARIZED=1
    break
  done
  [[ "$NOTARIZED" == "1" ]] || {
    echo "Notarization failed (profiles tried: ${PROFILES[*]})." >&2
    exit 1
  }
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG"
fi

echo "✅ $DMG  (version $VERSION, build $BUILD)"
