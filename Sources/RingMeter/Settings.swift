import SwiftUI

/// The widgets the app can show. Each one is its own window.
enum Module: String, CaseIterable {
    case local
    case remote
}

/// User choices that are remembered between launches.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    /// Semi-transparent, blurred "glass" look instead of the solid dark panel.
    @Published var glass: Bool {
        didSet { defaults.set(glass, forKey: "glass") }
    }

    /// Show this Mac's widget. Stays on whenever no remote machine is shown.
    @Published var showLocal: Bool {
        didSet { defaults.set(showLocal, forKey: "showLocal") }
    }

    /// The `Host` alias from `~/.ssh/config` to show instead of this Mac (nil = no remote widget).
    @Published var remoteHost: String? {
        didSet { defaults.set(remoteHost, forKey: "remoteHost") }
    }

    /// The widgets shown in their small form, as two vertical bars.
    @Published private(set) var compact: Set<Module>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        glass = defaults.bool(forKey: "glass")
        remoteHost = defaults.string(forKey: "remoteHost")
        showLocal = defaults.object(forKey: "showLocal") as? Bool ?? true
        compact = Set((defaults.stringArray(forKey: "compactWidgets") ?? []).compactMap(Module.init(rawValue:)))
        if remoteHost == nil { showLocal = true }
    }

    /// The widgets on screen, in order (top to bottom when first placed).
    var widgets: [Module] {
        Module.allCases.filter { $0 == .local ? showLocal : remoteHost != nil }
    }

    /// Switches a widget between its full and small form.
    func setCompact(_ widget: Module, _ on: Bool) {
        if on { compact.insert(widget) } else { compact.remove(widget) }
        defaults.set(Module.allCases.filter { compact.contains($0) }.map(\.rawValue), forKey: "compactWidgets")
    }

    /// The widget's cross. Closing the last one quits the app; it stays switched on,
    /// so it is there again at the next launch.
    func close(_ widget: Module, quit: () -> Void) {
        guard widgets.count > 1 else { return quit() }
        switch widget {
        case .local: showLocal = false
        case .remote: remoteHost = nil
        }
    }
}
