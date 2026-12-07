import AppKit
import SwiftUI
import Combine

/// Borderless, always-on-top panel that can be dragged by its background
/// and never steals focus from the app you are working in.
final class FloatingPanel: NSPanel, NSWindowDelegate {
    /// Size of the widget at 100%.
    static let baseSize = WidgetLayout.widget

    /// Which panels are stacked in the window: this Mac's widget, its drop-down list of top apps
    /// (when open) and the remote machine's widget. The window is taller the more there are.
    private var showLocal = true
    private var showRemote = false
    private var trayOpen = false

    /// Heights (at 100%) of the stacked panels, top to bottom.
    private var rows: [CGFloat] {
        WidgetLayout.rows(local: showLocal, remote: showRemote, tray: trayOpen)
    }

    /// Size at 100% in the current state.
    private var currentBase: NSSize {
        NSSize(width: WidgetLayout.widget.width,
               height: WidgetLayout.stackHeight(local: showLocal, remote: showRemote, tray: trayOpen))
    }

    /// Blurs whatever is behind the widget. Only visible in glass mode.
    private let glassView = NSVisualEffectView()

    /// Holds the blur layer at the back and the SwiftUI widget in front.
    /// (The blur layer is hidden when glass is off, so it must not be the parent of the widget.)
    private let container = NSView()

    init(scale: CGFloat) {
        let base = FloatingPanel.baseSize
        super.init(
            contentRect: NSRect(
                origin: .zero,
                size: NSSize(width: base.width * scale, height: base.height * scale)
            ),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        delegate = self

        // The glass follows the system appearance: light glass in light mode, dark glass in dark mode.
        glassView.material = .popover
        glassView.blendingMode = .behindWindow
        glassView.state = .active
        // Partly see-through, so the desktop behind shows through the blur and the tint
        // visibly follows whatever is under the widget.
        glassView.alphaValue = 0.55
        glassView.isHidden = true
        contentView = container
        glassView.frame = container.bounds
        glassView.autoresizingMask = [.width, .height]
        container.addSubview(glassView)
    }

    /// Puts the SwiftUI widget on top of the (optional) blur layer.
    func install(content: NSView) {
        content.frame = container.bounds
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
    }

    /// Turns the blurred glass background on or off.
    func setGlass(_ on: Bool) {
        glassView.isHidden = !on
        updateGlassMask()
        invalidateShadow()
    }

    /// Rounds the blur to the widget's corners (24 pt at 100%).
    private func updateGlassMask() {
        let size = glassView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let s = scale
        let radius = 24 * s
        let heights = rows.map { $0 * s }
        let gap = WidgetLayout.trayGap * s
        glassView.maskImage = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            // One rounded shape per stacked panel, first one at the top.
            var top = rect.height
            for height in heights {
                let panel = NSRect(x: 0, y: top - height, width: rect.width, height: height)
                NSBezierPath(roundedRect: panel, xRadius: radius, yRadius: radius).fill()
                top -= height + gap
            }
            return true
        }
    }

    func windowDidResize(_ notification: Notification) {
        updateGlassMask()
    }

    /// Edge-dragging keeps the widget's proportions and stays between 25% and 300%.
    /// This only shapes what the user drags; sizes we set in code are applied as they are.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let base = currentBase
        let width = min(max(frameSize.width, base.width * 0.25), base.width * 3)
        return NSSize(width: width, height: width * base.height / base.width)
    }

    /// Current size as a multiple of the base size (1 = 100%).
    var scale: CGFloat { frame.width / FloatingPanel.baseSize.width }

    /// Resizes to a multiple of the base size, keeping the top-left corner in place.
    func setScale(_ requested: CGFloat, animate: Bool = true) {
        let base = currentBase
        let scale = min(3, max(0.25, requested))
        let newSize = NSSize(width: base.width * scale, height: base.height * scale)
        var newFrame = frame
        newFrame.origin.y += frame.height - newSize.height
        newFrame.size = newSize
        setFrame(newFrame, display: true, animate: animate)
    }

    /// Changes which panels are stacked, growing or shrinking the window downward.
    func setLayout(local: Bool, remote: Bool, tray: Bool, animate: Bool = false) {
        guard (local, remote, tray) != (showLocal, showRemote, trayOpen) else { return }
        let s = scale
        let grows = WidgetLayout.stackHeight(local: local, remote: remote, tray: tray) > currentBase.height
        showLocal = local
        showRemote = remote
        trayOpen = tray
        let newSize = NSSize(width: frame.width, height: currentBase.height * s)
        var newFrame = frame
        newFrame.origin.y += frame.height - newSize.height   // keep the widget where it is
        newFrame.size = newSize
        if grows, let visible = (screen ?? NSScreen.main)?.visibleFrame, newFrame.minY < visible.minY {
            newFrame.origin.y = visible.minY                 // near the bottom of the screen: slide up to fit
        }
        setFrame(newFrame, display: true, animate: animate)
        updateGlassMask()
        // Make SwiftUI lay out again for the new stack, in case it missed the resize.
        contentView?.subviews.forEach { $0.needsLayout = true; $0.layoutSubtreeIfNeeded() }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let sampler = SystemSampler()
    private let settings = AppSettings.shared
    private let monitor = ProcessMonitor()
    private let remote = RemoteSampler()
    private var panel: FloatingPanel?
    private var cancellables = Set<AnyCancellable>()

    private let panelName = "RingMeterPanel"

    func applicationDidFinishLaunching(_ notification: Notification) {
        sampler.start()

        let stored = UserDefaults.standard.object(forKey: "scale") as? Double ?? 1
        let scale = CGFloat(min(3, max(0.25, stored)))

        let panel = FloatingPanel(scale: scale)
        let hosting = NSHostingView(
            rootView: ScaledMeter()
                .environmentObject(sampler)
                .environmentObject(settings)
                .environmentObject(monitor)
                .environmentObject(remote)
        )
        hosting.sizingOptions = []   // the window decides the size, not the SwiftUI content
        panel.install(content: hosting)

        // Restore the last position, or start in the top-right corner.
        if panel.setFrameUsingName(panelName) {
            panel.setScale(scale, animate: false)
        } else if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: visible.maxX - panel.frame.width - 24,
                y: visible.maxY - panel.frame.height - 24
            ))
        }
        panel.setFrameAutosaveName(panelName)
        panel.orderFrontRegardless()
        self.panel = panel

        // Apply the saved glass choice now, and again whenever it changes.
        settings.$glass
            .sink { [weak panel] glass in panel?.setGlass(glass) }
            .store(in: &cancellables)

        // Stack this Mac's widget, its drop-down panels and the remote widget as they are switched on.
        // @Published announces a change before it is stored, so wait one turn of the run loop:
        // resizing the window (animated) in the middle of that left SwiftUI showing the old layout.
        Publishers.CombineLatest3(settings.$showLocal, settings.$remoteHost, monitor.$isOpen)
            .receive(on: DispatchQueue.main)
            .sink { [weak panel] local, host, open in
                panel?.setLayout(local: local, remote: host != nil, tray: open && local)
            }
            .store(in: &cancellables)

        // Read the remote machine whenever one is chosen.
        settings.$remoteHost
            .sink { [weak self] host in
                self?.remote.configure(host: host, active: host != nil)
            }
            .store(in: &cancellables)

        // The list of top apps belongs to this Mac's widget, so it closes when that is hidden.
        settings.$showLocal
            .sink { [weak self] local in
                if !local { self?.monitor.isOpen = false }
            }
            .store(in: &cancellables)

        // Remember the size the user picked (menu or edge drag).
        NotificationCenter.default
            .publisher(for: NSWindow.didResizeNotification, object: panel)
            .sink { [weak panel] _ in
                guard let panel, panel.isVisible else { return }
                UserDefaults.standard.set(Double(panel.scale), forKey: "scale")
            }
            .store(in: &cancellables)
    }

    func applicationWillTerminate(_ notification: Notification) {
        remote.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
