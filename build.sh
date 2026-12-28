#!/bin/bash
# Builds ClaudeTasksBar.app (menu-bar only, no Dock icon) with its desktop widget, and optionally installs it.
# Usage: ./build.sh            -> build/ClaudeTasksBar.app
#        ./build.sh install    -> also copies to ~/Applications and launches it
# SIGN_ID picks the codesigning identity. Widgets need a real certificate, so it defaults to the
# first Apple Development identity in the keychain and falls back to ad-hoc ("-") if there is none.
set -euo pipefail
cd "$(dirname "$0")"
DEFAULT_ID=$(security find-identity -v -p codesigning | grep -v REVOKED | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
SIGN_ID="${SIGN_ID:-${DEFAULT_ID:--}}"
echo "Signing with: $SIGN_ID"

swift build -c release
APP=build/ClaudeTasksBar.app
APPEX="$APP/Contents/PlugIns/ClaudeTasksWidget.appex"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APPEX/Contents/MacOS"
cp .build/release/ClaudeTasksBar "$APP/Contents/MacOS/"
cp .build/release/ClaudeTasksWidget "$APPEX/Contents/MacOS/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Claude Tasks</string>
  <key>CFBundleIdentifier</key><string>local.claudetasksbar</string>
  <key>CFBundleExecutable</key><string>ClaudeTasksBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>local.claudetasksbar</string>
    <key>CFBundleURLSchemes</key><array><string>claudetasks</string></array>
  </dict></array>
</dict>
</plist>
PLIST

cat > "$APPEX/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Claude Tasks Widget</string>
  <key>CFBundleDisplayName</key><string>Claude Tasks</string>
  <key>CFBundleIdentifier</key><string>local.claudetasksbar.widget</string>
  <key>CFBundleExecutable</key><string>ClaudeTasksWidget</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSExtension</key>
  <dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict>
</plist>
PLIST

# iPhone sync (optional): CloudKit needs a provisioning profile for this app id with the iCloud
# capability and our container. Without MAC_PROFILE the app is signed as before and sync stays off.
#   MAC_PROFILE=~/Downloads/ClaudeTasksBar.provisionprofile TEAM_ID=ABCDE12345 ./build.sh install
# CK_ENV=Production if the iPhone app is a TestFlight/App Store build (default: Development).
APP_SIGN_ARGS=()
if [[ -n "${MAC_PROFILE:-}" ]]; then
  : "${TEAM_ID:?set TEAM_ID (your Apple Developer team id) along with MAC_PROFILE}"
  cp "$MAC_PROFILE" "$APP/Contents/embedded.provisionprofile"
  cat > build/App.entitlements <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.application-identifier</key><string>$TEAM_ID.local.claudetasksbar</string>
  <key>com.apple.developer.team-identifier</key><string>$TEAM_ID</string>
  <key>com.apple.developer.icloud-services</key><array><string>CloudKit</string></array>
  <key>com.apple.developer.icloud-container-identifiers</key><array><string>iCloud.local.claudetasksbar</string></array>
  <key>com.apple.developer.icloud-container-environment</key><string>${CK_ENV:-Development}</string>
</dict>
</plist>
ENT
  APP_SIGN_ARGS=(--entitlements build/App.entitlements)
  echo "iPhone sync: on (CloudKit ${CK_ENV:-Development})"
fi

# Sign inside-out: the extension (sandboxed) first, then the app around it.
codesign --force --sign "$SIGN_ID" --entitlements Support/Widget.entitlements "$APPEX"
codesign --force --sign "$SIGN_ID" ${APP_SIGN_ARGS[@]+"${APP_SIGN_ARGS[@]}"} "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x ClaudeTasksBar || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/ClaudeTasksBar.app
  cp -R "$APP" ~/Applications/
  open ~/Applications/ClaudeTasksBar.app
  echo "Installed to ~/Applications and launched"
fi
