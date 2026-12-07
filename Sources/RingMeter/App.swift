import AppKit

// Entry point: an "accessory" app (no Dock icon, no menu bar) that only shows the floating widget.
@main
enum RingMeterApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
