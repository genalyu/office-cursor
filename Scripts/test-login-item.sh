#!/bin/sh
# This integration check registers its own signed fixture in a disposable macOS user session.
set -eu
cd "$(dirname "$0")/.."
if [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ]; then
    echo "Run the login-item integration check on a disposable GitHub-hosted macOS runner." >&2
    exit 2
fi
scratch=$(mktemp -d)
mkdir -p "$HOME/Applications"
app=$(mktemp -d "$HOME/Applications/OfficeCursorLoginTest.XXXXXX")/LoginTest.app
trap 'rm -rf "$scratch" "${app%/*}"' EXIT
mkdir -p "$app/Contents/MacOS"
identifier="io.github.genalyu.LoginTest.$(uuidgen)"
/usr/bin/plutil -create xml1 "$app/Contents/Info.plist"
for pair in "CFBundleIdentifier:$identifier" "CFBundleExecutable:LoginTest" "CFBundleName:LoginTest" "CFBundlePackageType:APPL" "CFBundleVersion:1"; do
    /usr/bin/plutil -insert "${pair%%:*}" -string "${pair#*:}" "$app/Contents/Info.plist"
done
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
import ServiceManagement

let result = URL(fileURLWithPath: CommandLine.arguments[1])
let service = SMAppService.mainApp
do {
    let initial = service.status
    guard initial == .notRegistered || initial == .notFound else { throw NSError(domain: "Unexpected initial status", code: initial.rawValue) }
    defer { try? LoginItemRegistration.setEnabled(false) }
    try LoginItemRegistration.setEnabled(true)
    try LoginItemRegistration.setEnabled(true)
    let registered = service.status
    guard registered == .enabled || registered == .requiresApproval else { throw NSError(domain: "Registration failed", code: registered.rawValue) }
    try LoginItemRegistration.setEnabled(false)
    try LoginItemRegistration.setEnabled(false)
    let final = service.status
    guard final == .notRegistered || final == .notFound else { throw NSError(domain: "Removal failed", code: final.rawValue) }
    try "PASS initial=\(initial.rawValue) registered=\(registered.rawValue) final=\(final.rawValue)".write(to: result, atomically: true, encoding: .utf8)
} catch {
    try? String(describing: error).write(to: result, atomically: true, encoding: .utf8)
    exit(1)
}
SWIFT
swiftc Sources/CursorApp/LoginItemRegistration.swift "$scratch/main.swift" -o "$app/Contents/MacOS/LoginTest"
codesign --force --sign - "$app"
open -n -g -W "$app" --args "$scratch/result"
cat "$scratch/result"
grep -q '^PASS ' "$scratch/result"
