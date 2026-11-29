#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ -n "${PPT_CURSOR_NOTARY_PROFILE:-}" ] && [ -z "${PPT_CURSOR_SIGN_IDENTITY:-}" ]; then
    echo "Notarization requires PPT_CURSOR_SIGN_IDENTITY (Developer ID Application)." >&2
    exit 1
fi
name="office-cursor-macOS-$(uname -m).zip"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
app="$temp/Office Cursor.app"
./Scripts/build-app.sh "$app" --with-runtime
ditto -c -k --keepParent "$app" "$temp/$name"
if [ -n "${PPT_CURSOR_NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$temp/$name" --keychain-profile "$PPT_CURSOR_NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    rm "$temp/$name"
    ditto -c -k --keepParent "$app" "$temp/$name"
fi
ditto -x -k "$temp/$name" "$temp/unpacked"
copy="$temp/unpacked/Office Cursor.app"
codesign --verify --deep --strict "$copy"
if [ -n "${PPT_CURSOR_NOTARY_PROFILE:-}" ]; then
    xcrun stapler validate "$copy"
    spctl --assess --type execute "$copy"
fi
test -x "$copy/Contents/MacOS/OfficeCursor"
for module in CursorCore MacIntegration; do
    test -d "$copy/Contents/Resources/OfficeCursor_${module}.bundle"
done
for resource in stage-drawing.py web_assets.py word_image.py shape_inserts.py; do
    cmp "Scripts/$resource" "$copy/Contents/Resources/$resource"
done
# Exercise the same bootstrap used for PowerPoint, after relocation. A host
# interpreter would fail with this PYTHONHOME even if it had Pillow installed.
PATH=/usr/bin:/bin PYTHONHOME=/office-cursor-no-host-runtime PYTHONPATH=/office-cursor-no-host-packages \
    "$copy/Contents/MacOS/OfficeCursor" --launch-native-worker "$PWD/Scripts/test-package-runtime.py" "$copy/Contents/Resources"
codesign --verify --deep --strict "$copy"
mkdir -p dist
mv "$temp/$name" "dist/$name"
(cd dist && shasum -a 256 "$name" > "$name.sha256")
