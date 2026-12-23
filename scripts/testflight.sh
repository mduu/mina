#!/usr/bin/env bash
# Archives the iOS app (MinaMobile) and uploads it to App Store Connect for TestFlight.
#
#   scripts/testflight.sh
#
# Needs the Apple ID of the team in Xcode (Settings › Accounts). The build number must be new for App Store
# Connect: bump CURRENT_PROJECT_VERSION first (see the new-version skill). After the upload, App Store Connect
# processes the build (some minutes) before testers get it.
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID="UYT5K989XD"
OUT=".build/testflight"
ARCHIVE="$OUT/MinaMobile.xcarchive"

rm -rf "$OUT"
mkdir -p "$OUT"

echo "▸ Archiving MinaMobile (Release)…"
xcodebuild -project Mina.xcodeproj -scheme MinaMobile -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -skipPackagePluginValidation \
  -allowProvisioningUpdates archive -quiet

VERSION=$(/usr/libexec/PlistBuddy -c "Print ApplicationProperties:CFBundleShortVersionString" "$ARCHIVE/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print ApplicationProperties:CFBundleVersion" "$ARCHIVE/Info.plist")

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

echo "▸ Uploading $VERSION ($BUILD) to App Store Connect…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates

echo "✅ Mina for iOS $VERSION ($BUILD) uploaded. TestFlight shows it once App Store Connect has processed it."
