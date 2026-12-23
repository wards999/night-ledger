#!/bin/bash
# Builds build/Sleep Manager.app and a disk image of it.
# The app is for Apple Silicon. ARCH=x86_64 exists only so Intel build machines can take screenshots.
set -euo pipefail
cd "$(dirname "$0")/.."

version="${VERSION:-0.5.0}" # VERSION is only for trying an update on build machines.
flags=(-c release --arch "${ARCH:-arm64}")
# Adds launch options that open test screens. Never used for the app people download.
[ "${SCREENSHOTS:-}" = 1 ] && flags+=(-Xswiftc -DSCREENSHOTS)
swift build "${flags[@]}"
binary="$(swift build "${flags[@]}" --show-bin-path)/SleepManager"

app="build/Sleep Manager.app"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
for size in 16 32 128 256 512; do
  sips -z $size $size Icon/icon.png --out "build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Icon/icon.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset
cp "$binary" "$app/Contents/MacOS/SleepManager"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<!-- The identifier keeps the app's first name, so settings carry over. -->
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.wards999.night-ledger</string>
<key>CFBundleName</key><string>Sleep Manager</string>
<key>CFBundleExecutable</key><string>SleepManager</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Used only if you choose to turn Bluetooth off during sleep.</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>${GITHUB_RUN_NUMBER:-1}</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

# The disk image holds the app and a shortcut to Applications to drag it onto.
dmg="build/SleepManager-$version.dmg"
mkdir build/dmg
ditto "$app" "build/dmg/Sleep Manager.app"
ln -s /Applications build/dmg/Applications
# hdiutil sometimes reports "Resource busy" on build machines, so allow a few tries.
for try in 1 2 3; do
  hdiutil create -volname "Sleep Manager" -srcfolder build/dmg -format UDZO -ov "$dmg" && break
  [ "$try" = 3 ] && exit 1
  sleep 5
done
rm -rf build/dmg

# Check the copy people will actually install.
hdiutil verify "$dmg"
mount="$(mktemp -d)"
hdiutil attach "$dmg" -readonly -nobrowse -mountpoint "$mount"
codesign --verify --strict "$mount/Sleep Manager.app"
cmp "$app/Contents/MacOS/SleepManager" "$mount/Sleep Manager.app/Contents/MacOS/SleepManager"
[ "$(readlink "$mount/Applications")" = /Applications ]
echo "DMG checked: $(ls "$mount" | tr '\n' ' ')"
hdiutil detach "$mount" || hdiutil detach -force "$mount"
lipo -archs "$app/Contents/MacOS/SleepManager"
