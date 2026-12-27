#!/bin/bash
# Builds .build/Stoker.app at the version in STOKER_VERSION, or that of the last release, and signs it.
# SIGN_WITH picks a certificate. Without it the first one in the keychain signs, or none.
set -euo pipefail
cd "$(dirname "$0")/.."; export PATH="$HOME/.blood/bin:$PATH"
version="${STOKER_VERSION:-$(git tag --list 'v*' --sort=-v:refname | sed -n '1s/^v//p')}"; version="${version:-0.1.0}"
from="${GITHUB_REPOSITORY:-$(git remote get-url origin | sed -E 's#^.*github\.com[:/]##; s#\.git$##')}"
app=.build/Stoker.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
blood build stoker.main --release -o "$app/Contents/MacOS/stoker"
cp assets/icon/AppIcon.icns "$app/Contents/Resources/"
plist() { # $1: the app, $2: its identifier, $3: what else it says
cat > "$1/Contents/Info.plist" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Stoker</string>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleExecutable</key><string>stoker</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>StokerReleases</key><string>$from</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
$3
</dict></plist>
XML
}
plist "$app" local.stoker ""
# What shows in the menu bar is an app of its own, so that opening Stoker opens the window while it runs.
menu="$app/Contents/Helpers/Stoker.app"
mkdir -p "$menu/Contents"
cp -R "$app/Contents/MacOS" "$app/Contents/Resources" "$menu/Contents/"
plist "$menu" local.stoker.menu "<key>LSUIElement</key><true/>"
# A certificate keeps the app's identity the same between builds, so the Keychain does not ask again after an update.
who="${SIGN_WITH:-$(security find-identity -v -p codesigning | awk 'NR==1 && $2 ~ /^[0-9A-F]{40}$/ {print $2}')}"
codesign -s "${who:--}" -f "$menu"
codesign -s "${who:--}" -f --entitlements scripts/stoker.entitlements "$app"
codesign --verify --deep --strict "$app"
[ "$("$app/Contents/MacOS/stoker" version)" = "$version" ]
