#!/bin/sh
# Read-only local diagnostics. Does not read credentials or send network requests.
set -u
cd "$(dirname "$0")/.."
host=${1:-powerpoint}
case "$#:$host" in 0:powerpoint|1:powerpoint|1:word) ;; *) echo "Usage: $0 [word|powerpoint]" >&2; exit 64 ;; esac
app="dist/Office Cursor.app/Contents/MacOS/OfficeCursor"
# Older builds ignore this flag and would start the model controller.
# Do not launch one as a supposedly key-free diagnostic.
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' 'dist/Office Cursor.app/Contents/Info.plist' 2>/dev/null || true)
case "$build" in ''|*[!0-9]*) build=0 ;; esac
if [ -x "$app" ] && [ "$build" -ge 58 ]; then
    exec "$app" --check-environment "$host"
fi
if [ "$host" = powerpoint ] && [ -x "$app" ] && [ "$build" -ge 45 ]; then
    exec "$app" --check-environment
fi
printf '尚无支持诊断的应用构建：以下为源码构建环境初检。重新构建后可在应用中运行环境检查。\n'
failed=0
check() {
    if command -v "$1" >/dev/null 2>&1; then
        printf 'OK   %s\n' "$1"
    else
        printf '缺少 %s\n' "$1"
        failed=1
    fi
}
check swift
if [ "$host" = word ]; then
    set -- 'Microsoft Word'
else
    check python3
    if python3 -c 'from PIL import Image' >/dev/null 2>&1; then
        printf 'OK   Pillow\n'
    else
        printf '缺少 Pillow：在 Python 虚拟环境中运行 pip install -r requirements.txt\n'
        failed=1
    fi
    set -- 'Microsoft PowerPoint' LibreOffice
fi
for app do
    if [ -d "/Applications/$app.app" ]; then
        printf 'OK   %s\n' "$app"
    elif [ "$app" = LibreOffice ] && command -v soffice >/dev/null 2>&1; then
        printf 'OK   LibreOffice (PATH)\n'
    else
        printf '缺少 %s：请安装桌面应用\n' "$app"
        failed=1
    fi
done
if command -v codex >/dev/null 2>&1; then
    printf 'OK   Codex CLI（也可在应用内选择 API）\n'
else
    printf '提示 Codex CLI 未在 PATH 中；可在应用内配置 API\n'
fi
exit "$failed"
