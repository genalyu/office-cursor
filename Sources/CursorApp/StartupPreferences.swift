import Foundation

/// Foreground following is enabled on installation. Pause and resume apply to both editors.
struct StartupPreferences {
    var defaults = UserDefaults.standard
    var followsOffice: Bool {
        get { defaults.object(forKey: "followForegroundOffice") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "followForegroundOffice") }
    }
}
