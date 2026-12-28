#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
swift build "$@" -c release --product SSHTunnel
binary="$(swift build "$@" -c release --show-bin-path)/SSHTunnel"

mkdir -p dist
staging="$(mktemp -d "$root/dist/.build.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
bundle="$staging/SSH Tunnel.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$binary" "$bundle/Contents/MacOS/SSHTunnel"
swift scripts/icon.swift "$staging/AppIcon.iconset"
/usr/bin/iconutil -c icns "$staging/AppIcon.iconset" -o "$bundle/Contents/Resources/AppIcon.icns"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>SSHTunnel</string>
    <key>CFBundleIdentifier</key><string>local.ssh-tunnel</string>
    <key>CFBundleName</key><string>SSH Tunnel</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon.icns</string>
    <key>CFBundleShortVersionString</key><string>1.5.0</string>
    <key>CFBundleVersion</key><string>9</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
/usr/bin/plutil -lint "$bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"

target="$root/dist/SSH Tunnel.app"
previous="$staging/Previous.app"
if [[ -d "$target" ]]; then
    /bin/mv "$target" "$previous"
fi
if ! /bin/mv "$bundle" "$target"; then
    if [[ -d "$previous" ]]; then
        /bin/mv "$previous" "$target"
    fi
    exit 1
fi
