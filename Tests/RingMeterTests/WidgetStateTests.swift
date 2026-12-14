import Foundation
import Testing
@testable import RingMeter

@MainActor
func freshSettings(remote: String? = nil, defaults: UserDefaults? = nil) -> AppSettings {
    let store = defaults ?? UserDefaults(suiteName: "RingMeterTests.\(UUID().uuidString)")!
    if let remote { store.set(remote, forKey: "remoteHost") }
    return AppSettings(defaults: store)
}

@MainActor
struct WidgetStateTests {
    func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "WidgetStateTests.\(UUID().uuidString)")!
    }

    @Test func widgetsStartFullAndOnlyThisMacIsShown() {
        let settings = freshSettings()
        #expect(settings.compact.isEmpty)
        #expect(settings.widgets == [.local])
    }

    @Test func minimizedIsRememberedPerWidget() {
        let defaults = freshDefaults()
        let settings = freshSettings(remote: "box", defaults: defaults)
        settings.setCompact(.local, true)
        settings.setCompact(.remote, true)
        settings.setCompact(.local, false)
        #expect(AppSettings(defaults: defaults).compact == [.remote])
    }

    @Test(arguments: [Module.local, Module.remote])
    func theCrossClosesOnlyThatWidget(widget: Module) {
        let settings = freshSettings(remote: "box")
        var quit = false
        settings.close(widget) { quit = true }
        #expect(!quit)
        #expect(settings.widgets == Module.allCases.filter { $0 != widget })
    }

    @Test(arguments: [Module.local, Module.remote])
    func closingTheLastWidgetQuitsAndKeepsItForNextTime(widget: Module) {
        let defaults = freshDefaults()
        let settings = freshSettings(remote: "box", defaults: defaults)
        settings.close(widget == .local ? .remote : .local) {}
        var quit = false
        settings.close(widget) { quit = true }
        #expect(quit)
        #expect(AppSettings(defaults: defaults).widgets == [widget])
    }
}
