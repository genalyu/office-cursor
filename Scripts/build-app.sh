#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product OfficeCursor
bin=$(swift build -c release --show-bin-path)
app=${1:-"dist/Office Cursor.app"}
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/OfficeCursor" "$app/Contents/MacOS/"
cp Scripts/stage-drawing.py Scripts/web_assets.py Scripts/word_image.py Scripts/shape_inserts.py "$app/Contents/Resources/"
cp Packaging/Info.plist "$app/Contents/"
icons=$(mktemp -d)
trap 'rm -rf "$icons"' EXIT
swift Scripts/make-icon.swift "$icons/AppIcon.iconset"
iconutil -c icns "$icons/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
for module in CursorCore MacIntegration; do
    ditto "$bin/OfficeCursor_${module}.bundle" "$app/Contents/Resources/OfficeCursor_${module}.bundle"
done
if [ "${2:-}" = "--with-runtime" ]; then
    python3 Scripts/bundle-python.py "$app/Contents/Resources/Runtime"
fi
if [ -n "${PPT_CURSOR_SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --entitlements Packaging/Release.entitlements \
        --sign "$PPT_CURSOR_SIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --deep --strict "$app"
echo "$app"
