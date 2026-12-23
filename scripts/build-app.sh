#!/bin/bash
# Builds build/Night Ledger.app and a zip of it.
# The app is for Apple Silicon. ARCH=x86_64 exists only so Intel build machines can take screenshots.
set -euo pipefail
cd "$(dirname "$0")/.."

version="0.1.0"
flags=(-c release --arch "${ARCH:-arm64}")
swift build "${flags[@]}"
binary="$(swift build "${flags[@]}" --show-bin-path)/NightLedger"

app="build/Night Ledger.app"
rm -rf build
mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/NightLedger"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.wards999.night-ledger</string>
<key>CFBundleName</key><string>Night Ledger</string>
<key>CFBundleExecutable</key><string>NightLedger</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>${GITHUB_RUN_NUMBER:-1}</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" build/NightLedger.zip
lipo -archs "$app/Contents/MacOS/NightLedger"
