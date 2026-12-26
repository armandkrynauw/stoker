#!/bin/bash
# Builds Stoker.app and puts it in /Applications. Pass a folder to put it somewhere else.
set -euo pipefail
cd "$(dirname "$0")/.."; export PATH="$HOME/.blood/bin:$PATH"
to="${1:-/Applications}/Stoker.app"
app=.build/Stoker.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
blood build stoker.main --release -o "$app/Contents/MacOS/stoker"
cp assets/icon/AppIcon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'S'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Stoker</string>
<key>CFBundleIdentifier</key><string>local.stoker</string>
<key>CFBundleExecutable</key><string>stoker</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
S
# A certificate keeps the app's identity the same between builds, so the Keychain does not ask again after an update.
who="$(security find-identity -v -p codesigning | awk 'NR==1 && $2 ~ /^[0-9A-F]{40}$/ {print $2}')"
codesign -s "${who:--}" -f --entitlements scripts/stoker.entitlements "$app"
mkdir -p "$to"
rsync -a --delete "$app/" "$to/"
echo "Installed $to"
