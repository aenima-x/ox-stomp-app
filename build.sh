#!/bin/zsh
# Builds dist/OX Stomp.app with the command line tools (Xcode not needed).
set -e
cd "${0:A:h}"
swift build -c release --disable-index-store --product OxStomp
final="dist/OX Stomp.app"
# Assembled aside and swapped in at the end, so a running copy is not disturbed.
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
app="$work/OX Stomp.app"
mkdir -p dist "$app/Contents/MacOS" "$app/Contents/Resources" "$work/icon.iconset"
cp "$(swift build -c release --show-bin-path)/OxStomp" "$app/Contents/MacOS/OxStomp"
OX_ICON="$work/icon.png" "$app/Contents/MacOS/OxStomp"
for s in 16 32 128 256 512; do
  sips -z $s $s "$work/icon.png" --out "$work/icon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$work/icon.png" --out "$work/icon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$work/icon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp -R art/images "$app/Contents/Resources/Art"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>OxStomp</string>
<key>CFBundleIdentifier</key><string>local.oxstomp.control</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>OX Stomp</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.9.13</string>
<key>CFBundleVersion</key><string>29</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$app"
rm -rf "$final"; mv "$app" "$final"
echo "Built: $final"
