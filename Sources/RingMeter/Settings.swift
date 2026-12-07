import SwiftUI

/// User choices that are remembered between launches.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// Semi-transparent, blurred "glass" look instead of the solid dark panel.
    @Published var glass: Bool {
        didSet { UserDefaults.standard.set(glass, forKey: "glass") }
    }

    /// Show this Mac's widget. Stays on whenever no remote machine is shown.
    @Published var showLocal: Bool {
        didSet { UserDefaults.standard.set(showLocal, forKey: "showLocal") }
    }

    /// The `Host` alias from `~/.ssh/config` to show instead of this Mac (nil = no remote widget).
    @Published var remoteHost: String? {
        didSet { UserDefaults.standard.set(remoteHost, forKey: "remoteHost") }
    }

    private init() {
        glass = UserDefaults.standard.bool(forKey: "glass")
        remoteHost = UserDefaults.standard.string(forKey: "remoteHost")
        showLocal = UserDefaults.standard.object(forKey: "showLocal") as? Bool ?? true
        if remoteHost == nil { showLocal = true }
    }
}
