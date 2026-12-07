import SwiftUI

/// User choices that are remembered between launches.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// Semi-transparent, blurred "glass" look instead of the solid dark panel.
    @Published var glass: Bool {
        didSet { UserDefaults.standard.set(glass, forKey: "glass") }
    }

    private init() {
        glass = UserDefaults.standard.bool(forKey: "glass")
    }
}
