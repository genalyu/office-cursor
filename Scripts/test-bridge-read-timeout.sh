#!/bin/sh
# Real subprocesses, no PowerPoint or authorization requests.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
func process(_ code: String) -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    p.arguments = ["-c", code]
    return p
}
for arguments in [[], ["document"], ["capture", "/tmp/example.docx"]] {
    let reader = process("import signal,time; signal.signal(signal.SIGTERM,signal.SIG_IGN); time.sleep(30)")
    let started = Date()
    do {
        _ = try BridgeProcess.collect(reader, arguments: arguments, readTimeout: 0.5)
        preconditionFailure("Unresponsive reader was not bounded")
    } catch {
        precondition(error.localizedDescription == BridgeProcess.timeoutMessage)
    }
    precondition(!reader.isRunning && Date().timeIntervalSince(started) < 4)
}
for arguments in [["apply", "fixture.json"], ["future-command"]] {
    let writer = process("import time; time.sleep(.3); print('finished')")
    let data = try BridgeProcess.collect(writer, arguments: arguments, readTimeout: 0.01)
    precondition(writer.terminationStatus == 0 && String(decoding: data, as: UTF8.self).contains("finished"))
    precondition(!BridgeProcess.isReadOnly(arguments))
}
let recovered = process("print('ready')")
let data = try BridgeProcess.collect(recovered, arguments: [], readTimeout: 2)
precondition(recovered.terminationStatus == 0 && String(decoding: data, as: UTF8.self).contains("ready"))
print("Snapshot/document reads are bounded, SIGTERM-resistant readers exit, writes remain uninterrupted, next read recovers")
SWIFT
swiftc Sources/MacIntegration/BridgeFailure.swift Sources/MacIntegration/BridgeProcess.swift "$tmp/main.swift" -o "$tmp/check"
"$tmp/check"
