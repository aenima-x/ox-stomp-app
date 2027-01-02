#!/bin/zsh
# Builds dist/OX Stomp.app with the command line tools (Xcode not needed).
set -e
cd "${0:A:h}"
# One app for each processor: this Mac's goes in dist/, and another one's, such as ./build.sh x86_64, in dist/<processor>/.
arch="${1:-$(uname -m)}"
[[ "$arch" == (arm64|x86_64) ]] || { echo "It's arm64 or x86_64, not $arch"; exit 1 }
flags=(-c release --disable-index-store --product OxStomp --triple "$arch-apple-macosx14.0" --scratch-path ".build/release-$arch")
swift build "${flags[@]}"
final="dist/OX Stomp.app"
[[ "$arch" == "$(uname -m)" ]] || final="dist/$arch/OX Stomp.app"
# Assembled aside and swapped in at the end, so a running copy is not disturbed.
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
app="$work/OX Stomp.app"
mkdir -p "${final:h}" "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${flags[@]}" --show-bin-path)/OxStomp" "$app/Contents/MacOS/OxStomp"
cp art/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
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
<key>CFBundleShortVersionString</key><string>1.3.0</string>
<key>CFBundleVersion</key><string>36</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>By Aenima-x</string>
</dict></plist>
P
codesign --force --sign - "$app"
rm -rf "$final"; mv "$app" "$final"
echo "Built: $final"
