#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
import CursorCore
precondition(OfficeHost(bundleIdentifier: "com.microsoft.Powerpoint") == .powerPoint)
precondition(OfficeHost(bundleIdentifier: "com.microsoft.word") == .word)
precondition(OfficeHost(bundleIdentifier: "com.microsoft.Words") == nil)
precondition(OfficeHost(bundleIdentifier: nil) == nil)

let suite = "OfficeCursor.Startup.Tests." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let startup = StartupPreferences(defaults: defaults)
precondition(startup.followsOffice)
defaults.set(true, forKey: "hasOpenedControls")
precondition(startup.followsOffice)
startup.followsOffice = false
precondition(!StartupPreferences(defaults: defaults).followsOffice)
startup.followsOffice = true
precondition(StartupPreferences(defaults: defaults).followsOffice)
let activity = EditingActivity(defaults: defaults)
let calendar = Calendar(identifier: .gregorian)
let today = calendar.startOfDay(for: Date())
func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
activity.record(.word, accepted: false, at: today)
activity.record(.word, accepted: true, at: today)
activity.record(.powerPoint, accepted: false, at: day(-6))
activity.record(.word, accepted: false, at: day(-29))
activity.record(.powerPoint, accepted: true, at: day(-30))
let days = EditingActivity(defaults: defaults).days
func counts(_ span: Int?) -> EditingDay { EditingActivity.interval(days, span: span, now: today).total }
precondition(counts(1) == EditingDay(word: 1, wordAccepted: 1))
precondition(counts(7).slides == 1 && counts(7).previews == 2)
precondition(counts(30).word == 2 && counts(30).slidesAccepted == 0)
precondition(counts(nil).accepted == 2)
precondition(EditingActivity.interval([:], span: nil).total == EditingDay())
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
swift build --target CursorCore >/dev/null
bin=$(swift build --show-bin-path)
swiftc -I "$bin/Modules" "$bin"/CursorCore.build/*.swift.o Sources/CursorApp/EditingActivity.swift Sources/CursorApp/StartupPreferences.swift Sources/CursorApp/PreviewActivityMonitor.swift "$tmp/main.swift" -o "$tmp/check"
"$tmp/check" "$tmp"
