#!/bin/sh
# Exercise release selection, archive verification and atomic replacement in a disposable installation.
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/old" "$scratch/new"
for spec in old:76 new:77; do
    app="$scratch/${spec%:*}/Office Cursor.app"
    mkdir -p "$app/Contents/MacOS"
    echo 'int main(void) { return 0; }' | cc -x c - -o "$app/Contents/MacOS/OfficeCursor"
    cp Packaging/Info.plist "$app/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${spec#*:}" "$app/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 0.9.0" "$app/Contents/Info.plist"
    codesign --force --sign - "$app"
done
ditto -c -k --keepParent "$scratch/new/Office Cursor.app" "$scratch/update.zip"
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
import CryptoKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let old = root.appendingPathComponent("old/Office Cursor.app")
let archive = root.appendingPathComponent("update.zip")
let bytes = try Data(contentsOf: archive)
let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
func release(_ tag: String, label: String = "", draft: Bool = false, hash: String = digest) -> [String: Any] {
    ["tag_name": tag, "draft": draft, "assets": [["name": GitHubUpdate.archiveName, "label": label, "state": "uploaded",
                                                "size": bytes.count, "digest": "sha256:" + hash]]]
}
func selection(_ records: [[String: Any]], after: Int = 76) throws -> GitHubUpdate? {
    try GitHubUpdate.newest(in: JSONSerialization.data(withJSONObject: records), after: after)
}
func version() throws -> String {
    let file = old.appendingPathComponent("Contents/Info.plist")
    return (try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as! [String: Any])["CFBundleVersion"] as! String
}
let update = try selection([release("v0.1.0-preview.600", draft: true), release("v0.9.0", label: "build-77"),
                            release("v0.1.0-preview.74")])!
precondition(update.build == 77 && update.version == "0.9.0")
let stable = try selection([release("v0.1.0", label: "build-80")])
let same = try selection([release("v0.1.0-preview.75")])
precondition(stable?.build == 80 && same == nil)
let bad = try selection([release("v0.9.0", label: "build-77", hash: String(repeating: "0", count: 64))])!
do { _ = try bad.prepare(file: archive, for: old); fatalError("Accepted a corrupt update") } catch is UpdateFailure {}
let wrong = try selection([release("v0.1.0-preview.99")])!
do { _ = try wrong.prepare(file: archive, for: old); fatalError("Accepted mismatched build") } catch is UpdateFailure {}
let prepared = try update.prepare(file: archive, for: old)
do { try prepared.install { _ in throw UpdateFailure("Relaunch failed") }; fatalError("Ignored restart failure") } catch is UpdateFailure {}
let restored = try version()
precondition(restored == "76")
try prepared.install { url in
    let installed = try version()
    precondition(url == old && installed == "77")
    try PreparedUpdate.run(url.appendingPathComponent("Contents/MacOS/OfficeCursor").path, [])
}
print("Verified release selection, digest, build identity, rollback, atomic installation and launch.")
SWIFT
swiftc Sources/CursorApp/GitHubUpdate.swift "$scratch/main.swift" -o "$scratch/test"
"$scratch/test" "$scratch"
