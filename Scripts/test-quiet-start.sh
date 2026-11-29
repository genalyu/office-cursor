#!/bin/sh
# Check the published app with both Office editors closed, on a fresh macOS runner.
set -eu
[ "${RUNNER_ENVIRONMENT:-}" = github-hosted ] || { echo "Requires a disposable GitHub-hosted macOS runner." >&2; exit 2; }
scratch=$(mktemp -d)
ditto -x -k "$1" "$scratch"
app="$scratch/Office Cursor.app"
domain=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")
if defaults read "$domain" >/dev/null 2>&1; then echo "Expected a fresh app profile." >&2; exit 1; fi
app_pid=
cleanup() {
    if [ -n "$app_pid" ]; then kill "$app_pid" 2>/dev/null || true; wait "$app_pid" 2>/dev/null || true; fi
    defaults delete "$domain" >/dev/null 2>&1 || true
    rm -rf "$scratch"
}
trap cleanup EXIT
cat > "$scratch/check.swift" <<'SWIFT'
import AppKit
let pid = Int(CommandLine.arguments[1])!
for _ in 0..<5 {
    let editors = ["com.microsoft.Word", "com.microsoft.Powerpoint"]
    precondition(editors.allSatisfy { NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty })
    guard let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { exit(2) }
    precondition(!rows.contains { ($0[kCGWindowOwnerPID as String] as? Int) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 })
    Thread.sleep(forTimeInterval: 0.5)
}
SWIFT
swiftc "$scratch/check.swift" -o "$scratch/check"
defaults write "$domain" hasOpenedControls -bool true
"$app/Contents/MacOS/OfficeCursor" --verbose > "$scratch/start.log" 2>&1 &
app_pid=$!
for attempt in $(seq 1 50); do
    if grep -q '在 PowerPoint 打开本地 PPTX 后开始预测' "$scratch/start.log"; then break; fi
    sleep 0.2
done
grep -q '在 PowerPoint 打开本地 PPTX 后开始预测' "$scratch/start.log"
"$scratch/check" "$app_pid"
kill -0 "$app_pid"
if pgrep -P "$app_pid" >/dev/null; then echo "Unexpected idle worker." >&2; exit 1; fi
echo "Returning user with no prior model session: no visible control window, running Office editor or child worker."
