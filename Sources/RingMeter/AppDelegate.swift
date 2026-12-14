import AppKit
import SwiftUI
import Combine

/// What a widget's view needs to know about its window.
@MainActor
final class WindowState: ObservableObject {
    /// Whether the mouse is over the window.
    @Published var isHovering = false {
        didSet { onHoverChange?(isHovering) }
    }
    /// Told once the new value is in place. (A `$isHovering` subscriber is told before, and resizing
    /// the window from there redraws the widget with the old value.)
    var onHoverChange: ((Bool) -> Void)?
    /// Set while a minimized widget shows its readings around it.
    @Published var wings: WingLayout?
    /// The right-click menu's size choice, for this window.
    var onPickSize: ((CGFloat) -> Void)?
}

/// Reports when the mouse enters or leaves. SwiftUI's `onHover` is not enough here:
/// the app is never active and its windows never become key, so tracking must be "always".
private final class HoverTrackingView: NSView {
    let state = WindowState()
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Added once: with .inVisibleRect it follows the view's size by itself, and replacing
        // it while the pointer is inside would lose the "mouse exited".
        guard area == nil else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { state.isHovering = true }
    override func mouseExited(with event: NSEvent) { state.isHovering = false }
}

/// Borderless, always-on-top panel that can be dragged by its background
/// and never steals focus from the app you are working in.
final class FloatingPanel: NSPanel, NSWindowDelegate {
    /// The widget this window shows. Each one moves and resizes on its own.
    let widget: Module

    /// Whether the widget is in its small form.
    private(set) var isCompact: Bool

    /// Whether the drop-down list of top apps is open under the widget.
    private(set) var trayOpen = false

    /// The sizes the user picked (1 = 100%) for the two forms. Kept apart from the frame,
    /// which is rounded to whole points and would drift with every switch.
    private var fullScale: CGFloat
    /// Nil until the bars are resized themselves; until then they follow the full size.
    private var smallScale: CGFloat?

    /// Whether there is a reading to show (always, for this Mac).
    var isLive = true {
        didSet {
            guard isLive != oldValue, state.wings != nil else { return }
            collapse()
            expand()
        }
    }

    /// Whether the main mouse button is held. Tests replace it, so a click elsewhere can't sway them.
    var isMouseDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }

    /// Where the position is saved. Not the window's autosave name, which would also save the wings.
    private var frameName: String?

    /// The size of the form now showing.
    private(set) var chosenScale: CGFloat {
        get { isCompact ? smallScale ?? fullScale : fullScale }
        set { if isCompact { smallScale = newValue } else { fullScale = newValue } }
    }

    /// The size to save for the form now showing: nil if the user never picked one.
    var pickedScale: CGFloat? { isCompact ? smallScale : fullScale }

    /// Where the picked size of the form now showing is saved.
    var sizeKey: String { FloatingPanel.sizeKey(widget, compact: isCompact) }

    static func sizeKey(_ widget: Module, compact: Bool) -> String {
        (widget == .local ? "scale" : "scale.remote") + (compact ? ".compact" : "")
    }

    /// Size at 100% in the current state.
    private var currentBase: NSSize {
        isCompact ? state.wings?.size ?? CompactLayout.size
            : NSSize(width: WidgetLayout.widget.width, height: WidgetLayout.height(trayOpen: trayOpen))
    }

    /// Blurs whatever is behind the widget. Only visible in glass mode.
    private let glassView = NSVisualEffectView()

    /// Holds the blur layer at the back and the SwiftUI widget in front.
    /// (The blur layer is hidden when glass is off, so it must not be the parent of the widget.)
    private let container = HoverTrackingView()

    /// Follows the mouse entering and leaving this window.
    var state: WindowState { container.state }

    init(widget: Module, scale: CGFloat, smallScale: CGFloat? = nil, compact: Bool) {
        self.widget = widget
        isCompact = compact
        fullScale = scale
        self.smallScale = smallScale
        let base = compact ? CompactLayout.size : WidgetLayout.widget
        let size = compact ? smallScale ?? scale : scale
        super.init(
            contentRect: NSRect(origin: .zero, size: NSSize(width: base.width * size, height: base.height * size)),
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
        isReleasedWhenClosed = false
        allowsToolTipsWhenApplicationIsInactive = true
        delegate = self
        state.onPickSize = { [weak self] size in self?.setScale(size) }
        state.onHoverChange = { [weak self] hovering in
            if hovering { self?.expand() } else { self?.collapse() }
        }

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

    /// Rounds the blur to the corners of the widget and of whatever is shown around it.
    private func updateGlassMask() {
        let size = glassView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let s = scale
        // Rounded shapes in widget points at 100%, top-left origin.
        let shapes: [(CGRect, CGFloat)]
        if let wings = state.wings {
            shapes = [(wings.panel, CompactLayout.cornerRadius)]
                + wings.parts.dropFirst().map { ($0, WingLayout.cornerRadius) }
        } else if isCompact {
            shapes = [(CGRect(origin: .zero, size: CompactLayout.size), CompactLayout.cornerRadius)]
        } else {
            let widget = CGRect(origin: .zero, size: WidgetLayout.widget)
            let trays = (0..<(trayOpen ? 2 : 0)).map { index in
                CGRect(x: 0, y: widget.maxY + WidgetLayout.trayGap
                           + CGFloat(index) * (WidgetLayout.trayHeight + WidgetLayout.trayGap),
                       width: widget.width, height: WidgetLayout.trayHeight)
            }
            shapes = ([widget] + trays).map { ($0, 24) }
        }
        glassView.maskImage = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            for (shape, radius) in shapes {
                let flipped = NSRect(x: shape.minX * s, y: rect.height - shape.maxY * s,
                                     width: shape.width * s, height: shape.height * s)
                NSBezierPath(roundedRect: flipped, xRadius: radius * s, yRadius: radius * s).fill()
            }
            return true
        }
    }

    /// The window without what is shown around a minimized widget on hover.
    var restFrame: NSRect {
        guard let wings = state.wings else { return frame }
        let s = scale
        return NSRect(x: frame.minX + (wings.panel.minX * s).rounded(),
                      y: frame.minY + ((wings.size.height - wings.panel.maxY) * s).rounded(),
                      width: frame.width - ((wings.size.width - wings.panel.width) * s).rounded(),
                      height: frame.height - ((wings.size.height - wings.panel.height) * s).rounded())
    }

    /// Makes room around a minimized widget for its readings; the bars stay where they are.
    private func expand() {
        // Not while something is being dragged across it.
        guard isCompact, state.wings == nil, !isMouseDown() else { return }
        let rest = frame
        let s = scale
        let visible = (screen ?? NSScreen.main)?.visibleFrame
        var side = WingLayout.Side.both
        var hostAbove = false
        if let visible {
            if rest.maxX + WingLayout.reach * s > visible.maxX {
                side = .left
            } else if rest.minX - WingLayout.reach * s < visible.minX {
                side = .right
            }
            hostAbove = rest.minY - (WingLayout.hostHeight(live: isLive) + WingLayout.gap) * s < visible.minY
        }
        let wings = WingLayout(widget: widget, live: isLive, side: side, hostAbove: hostAbove, scale: s)
        state.wings = wings
        setFrame(NSRect(x: rest.minX - (wings.panel.minX * s).rounded(),
                        y: rest.minY - ((wings.size.height - wings.panel.maxY) * s).rounded(),
                        width: rest.width + ((wings.size.width - wings.panel.width) * s).rounded(),
                        height: rest.height + ((wings.size.height - wings.panel.height) * s).rounded()),
                 display: true)
        updateGlassMask()
        invalidateShadow()
    }

    func collapse() {
        guard state.wings != nil else { return }
        let rest = restFrame
        state.wings = nil
        setFrame(rest, display: true)
        savePosition()   // it may have been dragged meanwhile
        updateGlassMask()
        invalidateShadow()
    }

    private func savePosition() {
        if let frameName, state.wings == nil { saveFrame(usingName: frameName) }
    }

    /// Stops saving the position, so a widget reopened during the fade-out can take it over.
    func forgetPosition() {
        frameName = nil
    }

    func windowDidMove(_ notification: Notification) {
        savePosition()
    }

    func windowDidResize(_ notification: Notification) {
        if inLiveResize { chosenScale = scale }
        savePosition()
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
    var scale: CGFloat {
        if !inLiveResize, let wings = state.wings { return wings.scale }
        return frame.width / currentBase.width
    }

    /// The user picked a size for the form now showing.
    func setScale(_ requested: CGFloat, animate: Bool = true) {
        collapse()
        chosenScale = min(3, max(0.25, requested))
        resize(to: chosenScale, animate: animate)
    }

    /// Resizes to a multiple of the base size, keeping the top-left corner in place.
    private func resize(to scale: CGFloat, animate: Bool) {
        let base = currentBase
        let newSize = NSSize(width: base.width * scale, height: base.height * scale)
        var newFrame = frame
        newFrame.origin.y += frame.height - newSize.height
        newFrame.size = newSize
        setFrame(newFrame, display: true, animate: animate)
    }

    /// Switches between the full and small form. The top-right corner stays put,
    /// so the button just clicked stays near the pointer.
    func setCompact(_ compact: Bool) {
        guard compact != isCompact else { return }
        collapse()
        isCompact = compact
        trayOpen = false
        let scale = chosenScale   // the new form's size
        let size = NSSize(width: currentBase.width * scale, height: currentBase.height * scale)
        var newFrame = NSRect(x: frame.maxX - size.width, y: frame.maxY - size.height,
                              width: size.width, height: size.height)
        if let visible = (screen ?? NSScreen.main)?.visibleFrame {
            newFrame.origin.x = max(visible.minX, min(newFrame.minX, visible.maxX - size.width))
            newFrame.origin.y = max(visible.minY, newFrame.minY)
        }
        let appears = isVisible && alphaValue == 1
        if appears { alphaValue = 0 }
        setFrame(newFrame, display: true)
        relayout()
        invalidateShadow()
        if appears {
            // The new form fades in rather than jumping into place.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                animator().alphaValue = 1
            }
        }
        // A window that shrank away from the pointer gets no "mouse exited".
        state.isHovering = newFrame.contains(NSEvent.mouseLocation)
    }

    /// Puts the window back where it was saved under `name` (or under `legacy`, which is then
    /// forgotten so no other widget lands on the same spot), else calls `place`. Keeps saving there.
    func restorePosition(name: String, legacy: String? = nil, otherwise place: () -> Void) {
        if !setFrameUsingName(name) {
            if let legacy, setFrameUsingName(legacy) {
                NSWindow.removeFrame(usingName: legacy)
            } else {
                place()
            }
        }
        frameName = name
        // The saved frame may be of the other form.
        resize(to: chosenScale, animate: false)
        savePosition()
    }

    /// Opens or closes the drop-down panels by growing or shrinking the window downward.
    func setTray(open: Bool) {
        let open = open && !isCompact
        guard open != trayOpen else { return }
        let s = scale
        trayOpen = open
        let newSize = NSSize(width: frame.width, height: currentBase.height * s)
        var newFrame = frame
        newFrame.origin.y += frame.height - newSize.height   // keep the widget where it is
        newFrame.size = newSize
        if open, let visible = (screen ?? NSScreen.main)?.visibleFrame, newFrame.minY < visible.minY {
            newFrame.origin.y = visible.minY                 // near the bottom of the screen: slide up to fit
        }
        setFrame(newFrame, display: true)
        relayout()
        if open && isVisible { orderFrontRegardless() }      // over a widget placed under this one
    }

    private func relayout() {
        updateGlassMask()
        // Make SwiftUI lay out again for the new shape, in case it missed the resize.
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
    /// One floating window per shown widget.
    private var panels: [Module: FloatingPanel] = [:]
    private var sizeSavers: [Module: AnyCancellable] = [:]
    private var cancellables = Set<AnyCancellable>()

    /// This Mac keeps the name the single window used, so it stays where it was.
    private let legacyName = "RingMeterPanel"

    private func frameName(_ widget: Module) -> String {
        widget == .local ? legacyName : legacyName + ".remote"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        sampler.start()
        syncPanels(animate: false)

        // Apply the saved glass choice now, and again whenever it changes.
        settings.$glass
            .sink { [weak self] glass in self?.panels.values.forEach { $0.setGlass(glass) } }
            .store(in: &cancellables)

        // Open or close windows as this Mac and the remote machine are switched on or off.
        // (@Published announces a change before it is stored, so act on the next turn.)
        Publishers.CombineLatest(settings.$showLocal, settings.$remoteHost)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncPanels() }
            .store(in: &cancellables)

        // Shrink or grow widgets as they are minimized or expanded.
        settings.$compact
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] compact in
                guard let self else { return }
                // The list of top apps belongs to the full widget.
                if compact.contains(.local) { self.monitor.isOpen = false }
                for (widget, panel) in self.panels { panel.setCompact(compact.contains(widget)) }
            }
            .store(in: &cancellables)

        monitor.$isOpen
            .receive(on: DispatchQueue.main)
            .sink { [weak self] open in self?.panels[.local]?.setTray(open: open) }
            .store(in: &cancellables)

        remote.$state
            .sink { [weak self] state in self?.panels[.remote]?.isLive = state == .live }
            .store(in: &cancellables)

        // Read the remote machine whenever one is chosen.
        settings.$remoteHost
            .sink { [weak self] host in
                self?.remote.configure(host: host, active: host != nil)
            }
            .store(in: &cancellables)
    }

    /// Makes the set of open windows match the shown widgets.
    private func syncPanels(animate: Bool = true) {
        let shown = settings.widgets
        for (widget, panel) in panels where !shown.contains(widget) {
            panels[widget] = nil
            sizeSavers[widget] = nil
            if widget == .local { monitor.isOpen = false }
            fadeOutAndClose(panel)
        }
        for widget in shown where panels[widget] == nil {
            let panel = makePanel(for: widget)
            panels[widget] = panel
            if animate { fadeIn(panel) }
        }
    }

    private func storedScale(_ key: String) -> CGFloat? {
        (UserDefaults.standard.object(forKey: key) as? Double).map { CGFloat(min(3, max(0.25, $0))) }
    }

    private func makePanel(for widget: Module) -> FloatingPanel {
        // A remote widget that was never resized starts at this Mac's size, and keeps it.
        let fullKey = FloatingPanel.sizeKey(widget, compact: false)
        let scale = storedScale(fullKey) ?? storedScale("scale") ?? 1
        UserDefaults.standard.set(Double(scale), forKey: fullKey)

        let panel = FloatingPanel(
            widget: widget,
            scale: scale,
            smallScale: storedScale(FloatingPanel.sizeKey(widget, compact: true)),
            compact: settings.compact.contains(widget)
        )
        let hosting = NSHostingView(
            rootView: ScaledMeter(widget: widget)
                .environmentObject(sampler)
                .environmentObject(settings)
                .environmentObject(monitor)
                .environmentObject(remote)
                .environmentObject(panel.state)
        )
        hosting.sizingOptions = []   // the window decides the size, not the SwiftUI content
        panel.install(content: hosting)
        // Before 1.3 there was one window, which held the remote widget alone if this Mac was hidden.
        if widget == .remote { panel.isLive = remote.state == .live }
        panel.restorePosition(name: frameName(widget),
                              legacy: widget == .remote && !settings.showLocal ? legacyName : nil) {
            place(panel)
        }
        panel.setGlass(settings.glass)
        panel.orderFrontRegardless()

        // Remember the size the user picked (menu or edge drag).
        sizeSavers[widget] = NotificationCenter.default
            .publisher(for: NSWindow.didResizeNotification, object: panel)
            .sink { [weak panel] _ in
                guard let panel, panel.isVisible, let scale = panel.pickedScale else { return }
                UserDefaults.standard.set(Double(scale), forKey: panel.sizeKey)
            }
        return panel
    }

    /// A new remote widget goes under this Mac's, and a new first widget in the top-right corner.
    private func place(_ panel: FloatingPanel) {
        guard let visible = NSScreen.main?.visibleFrame else { return }
        if panel.widget == .remote, let local = panels[.local] {
            let gap = WidgetLayout.trayGap * local.scale
            let below = local.frame.minY - gap - panel.frame.height
            panel.setFrameOrigin(NSPoint(
                x: local.frame.maxX - panel.frame.width,
                y: below < visible.minY ? local.frame.maxY + gap : below
            ))
        } else {
            panel.setFrameOrigin(NSPoint(
                x: visible.maxX - panel.frame.width - 24,
                y: visible.maxY - panel.frame.height - 24
            ))
        }
    }

    private static let fadeDuration: TimeInterval = 0.18

    private func fadeIn(_ panel: NSPanel) {
        panel.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            panel.animator().alphaValue = 1
        }
    }

    private func fadeOutAndClose(_ panel: FloatingPanel) {
        panel.collapse()
        panel.forgetPosition()
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fadeDuration
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.close()
        })
    }

    func applicationWillTerminate(_ notification: Notification) {
        // What is shown around a widget on hover is not part of its saved place.
        panels.values.forEach { $0.collapse() }
        remote.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
