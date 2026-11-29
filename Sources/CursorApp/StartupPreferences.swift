import Foundation

/// Restore explicit session intent and recognize preferences written by older builds.
struct StartupPreferences {
    var defaults = UserDefaults.standard

    func needsWelcome(hasSavedConnection: Bool) -> Bool {
        !defaults.bool(forKey: "hasOpenedControls") && !defaults.bool(forKey: "hasStartedSession") &&
            !defaults.bool(forKey: "hasUsedWord") && !hasSavedConnection
    }

    func openedControls() { defaults.set(true, forKey: "hasOpenedControls") }

    var resumesPowerPoint: Bool {
        get { defaults.object(forKey: "resumePowerPointOnLaunch") as? Bool ?? defaults.bool(forKey: "hasStartedSession") }
        nonmutating set { defaults.set(newValue, forKey: "resumePowerPointOnLaunch") }
    }

    func startedPowerPoint(followingEditor: Bool) {
        defaults.set(true, forKey: "hasStartedSession")
        resumesPowerPoint = followingEditor
    }
}
