#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
precondition(OfficeHost(bundleIdentifier: "com.microsoft.Powerpoint") == .powerPoint)
precondition(OfficeHost(bundleIdentifier: "com.microsoft.word") == .word)
precondition(OfficeHost(bundleIdentifier: "com.microsoft.Words") == nil)
precondition(OfficeHost(bundleIdentifier: nil) == nil)

let suite = "OfficeCursor.Startup.Tests." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let startup = StartupPreferences(defaults: defaults)
precondition(startup.needsWelcome(hasSavedConnection: false) && !startup.resumesPowerPoint)
precondition(!startup.needsWelcome(hasSavedConnection: true))
defaults.set(true, forKey: "hasUsedWord")
precondition(!startup.needsWelcome(hasSavedConnection: false) && !startup.resumesPowerPoint)
defaults.removeObject(forKey: "hasUsedWord")
startup.openedControls()
precondition(!startup.needsWelcome(hasSavedConnection: false))
defaults.set(true, forKey: "hasStartedSession")
precondition(startup.resumesPowerPoint)
startup.resumesPowerPoint = false
precondition(!StartupPreferences(defaults: defaults).resumesPowerPoint)
startup.startedPowerPoint(followingEditor: true)
precondition(startup.resumesPowerPoint)
startup.startedPowerPoint(followingEditor: false)
precondition(!startup.resumesPowerPoint)
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
var callbacks = 0
var monitor: PreviewActivityMonitor? = PreviewActivityMonitor(directory: directory) { callbacks += 1 }
func run(for seconds: TimeInterval) {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
}
monitor!.setForeground(false)
let hidden = callbacks
run(for: 0.7)
precondition(callbacks == hidden, "Hidden preview still polls")
let command = directory.appendingPathComponent("stop")
try Data().write(to: command, options: .atomic)
let deadline = Date(timeIntervalSinceNow: 3)
while callbacks == hidden && Date() < deadline { run(for: 0.01) }
precondition(callbacks > hidden, "Hidden preview missed a session command")
monitor!.setForeground(true)
let active = callbacks
run(for: 0.65)
precondition(callbacks > active, "Visible preview stopped checking its baseline")
monitor!.setForeground(false)
let background = callbacks
run(for: 0.65)
precondition(callbacks == background)
monitor = nil
print("Exact editor identities, hidden preview command wakeup, foreground sampling and idle suspension passed")
SWIFT
swiftc Sources/CursorApp/StartupPreferences.swift Sources/CursorApp/PreviewActivityMonitor.swift Sources/CursorCore/OfficeDocument.swift "$tmp/main.swift" -o "$tmp/check"
"$tmp/check" "$tmp"
