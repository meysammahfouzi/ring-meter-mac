import AppKit
import SwiftUI
import Testing
@testable import RingMeter

@MainActor
struct MiniLayoutTests {
    @Test(arguments: Module.allCases, [0.25, 0.4, 1.0, 3.0])
    func theTwoButtonsFitInsideTheSmallShape(widget: Module, scale: Double) {
        let size = CompactLayout.size(for: widget)
        let corner = CompactLayout.cornerRadius
        let frames = CompactLayout.buttonFrames(scale: scale)
        #expect(frames.count == 2)
        for frame in frames {
            let dx = max(0, corner - frame.midX, frame.midX - (size.width - corner))
            let dy = max(0, corner - frame.midY, frame.midY - (size.height - corner))
            #expect(hypot(dx, dy) + frame.width / 2 <= corner)
            #expect(CGRect(origin: .zero, size: size).contains(frame))
            #expect(frame.maxY <= CompactLayout.valueTop)   // clear of the percentages
        }
        #expect(!frames[0].intersects(frames[1]))
    }

    /// No room is kept for what only shows on hover: the bars start at the top.
    @Test(arguments: Module.allCases)
    func theBarsFillThePanel(widget: Module) {
        let rows = CompactLayout.barHeight + CompactLayout.labelGap + CompactLayout.labelHeight
            + (widget == .remote ? CompactLayout.hostHeight : 0)
        let margin = CompactLayout.size(for: widget).height - rows
        #expect(CompactLayout.barTop <= 12)
        #expect(margin - CompactLayout.barTop >= 6 && margin - CompactLayout.barTop <= 10)
        #expect(CompactLayout.valueTop + CompactLayout.valueHeight < CompactLayout.barTop + CompactLayout.barHeight)
    }

    @Test func aBarLightsFromTheBottomInProportion() {
        #expect(CompactLayout.litCount(value: 0) == 0)
        #expect(CompactLayout.litCount(value: 0.5) == CompactLayout.segmentCount / 2)
        #expect(CompactLayout.litCount(value: 1.7) == CompactLayout.segmentCount)
    }

    /// The corner buttons of the full widget must stay off the RAM ring's pills.
    @Test(arguments: [0.25, 0.4, 1.0, 3.0])
    func cornerButtonsStayOffTheRamRing(scale: Double) {
        let d = HoverControlLayout.diameter(scale: scale)
        let ringCenter = CGPoint(x: 250, y: 88)
        for index in 0..<2 {
            let x = WidgetLayout.widget.width - HoverControlLayout.trailingInset - d / 2
                - CGFloat(index) * (d + HoverControlLayout.spacing)
            let y = HoverControlLayout.topInset + d / 2
            #expect(hypot(x - ringCenter.x, y - ringCenter.y) - d / 2 >= 61.5)
        }
    }
}

@MainActor
struct MiniWindowTests {
    @Test(arguments: [0.4, 1.0, 2.0])
    func theSmallFormStartsAtTheFullSizeAndStaysAtTheTopRight(scale: Double) {
        let panel = FloatingPanel(widget: .local, scale: scale, compact: false)
        // Inside whatever screen there is (CI's is small), with room below for the taller bars.
        let visible = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrameOrigin(NSPoint(x: visible.minX + 20, y: visible.minY + 200))
        let full = panel.frame
        panel.setCompact(true)
        #expect(abs(panel.frame.width - CompactLayout.width * scale) < 1)
        #expect(panel.frame.maxX == full.maxX)
        #expect(panel.frame.maxY == full.maxY)
        #expect(panel.sizeKey == "scale.compact")
        #expect(panel.pickedScale == nil)   // nothing was picked, so nothing to save
        panel.setCompact(false)
        #expect(abs(panel.frame.width - full.width) < 1)
        #expect(panel.sizeKey == "scale")
    }

    @Test func untilTheBarsAreResizedTheyFollowTheFullSize() {
        let panel = FloatingPanel(widget: .local, scale: 1, compact: false)
        panel.setCompact(true)
        panel.setCompact(false)
        panel.setScale(0.5, animate: false)
        panel.setCompact(true)
        #expect(panel.frame.width == CompactLayout.width * 0.5)
    }

    @Test func resizingTheBarsLeavesTheFullWidgetAlone() {
        let panel = FloatingPanel(widget: .remote, scale: 0.5, compact: true)
        #expect(panel.sizeKey == "scale.remote.compact")
        panel.setScale(2, animate: false)
        #expect(panel.frame.width == CompactLayout.width * 2)
        #expect(panel.pickedScale == 2)
        panel.setCompact(false)
        #expect(panel.frame.width == 169)
    }

    @Test func aFrameSavedInTheOtherFormIsRestoredAtTheRightSize() {
        let name = "RingMeterTests.\(UUID().uuidString)"
        defer { NSWindow.removeFrame(usingName: name) }
        FloatingPanel(widget: .local, scale: 0.4, compact: false).saveFrame(usingName: name)
        let panel = FloatingPanel(widget: .local, scale: 0.4, compact: true)
        panel.restorePosition(name: name) {}
        #expect(abs(panel.frame.width - CompactLayout.width * 0.4) < 1)
        #expect(panel.pickedScale == nil)
    }

    @Test func anInheritedPositionIsForgottenByItsOldName() {
        let old = "RingMeterTests.\(UUID().uuidString)", new = old + ".remote"
        defer { [old, new].forEach { NSWindow.removeFrame(usingName: $0) } }
        FloatingPanel(widget: .local, scale: 1, compact: false).saveFrame(usingName: old)
        var placed = false
        FloatingPanel(widget: .remote, scale: 1, compact: false).restorePosition(name: new, legacy: old) { placed = true }
        #expect(!placed)
        #expect(!FloatingPanel(widget: .local, scale: 1, compact: false).setFrameUsingName(old))
    }

    @Test func theTrayGrowsOnlyTheFullWidgetAndClosesWhenMinimized() {
        let panel = FloatingPanel(widget: .local, scale: 1, compact: false)
        panel.setFrameOrigin(NSPoint(x: 400, y: 600))
        panel.setTray(open: true)
        #expect(panel.frame.height == WidgetLayout.height(trayOpen: true))
        panel.setCompact(true)
        #expect(panel.frame.size == CompactLayout.size(for: .local))
        panel.setTray(open: true)
        #expect(panel.frame.size == CompactLayout.size(for: .local))
    }
}

/// Draws each widget for real, so a view that is missing something it needs fails here.
@MainActor
struct MiniRenderTests {
    private func render(widget: Module, compact: Bool, hovering: Bool) -> (FloatingPanel, NSBitmapImageRep) {
        let settings = freshSettings(remote: "box")
        settings.setCompact(widget, compact)
        let panel = FloatingPanel(widget: widget, scale: 1, compact: compact)
        let host = NSHostingView(rootView: ScaledMeter(widget: widget)
            .environmentObject(settings)
            .environmentObject(SystemSampler())
            .environmentObject(ProcessMonitor())
            .environmentObject(RemoteSampler())
            .environmentObject(panel.state)
            // No animation: CI's virtual display may never advance one.
            .transaction { $0.animation = nil })
        host.sizingOptions = []
        panel.install(content: host)
        panel.alphaValue = 0.01   // on screen, so it draws as it does for real
        panel.orderFrontRegardless()
        panel.state.isHovering = hovering
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        host.layoutSubtreeIfNeeded()
        let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: image)
        panel.close()
        return (panel, image)
    }

    /// Whether the close button's red is there, a little off its middle to miss the white cross.
    private func showsCross(_ image: NSBitmapImageRep, panel: FloatingPanel, compact: Bool) -> Bool {
        let width = compact ? CompactLayout.width : WidgetLayout.widget.width
        let d = HoverControlLayout.diameter(scale: 1)
        let frame = compact
            ? CompactLayout.buttonFrames(scale: 1)[1]
            : CGRect(x: width - HoverControlLayout.trailingInset - d, y: HoverControlLayout.topInset,
                     width: d, height: d)
        let perPoint = Double(image.pixelsWide) / width
        let color = image.colorAt(x: Int((frame.midX - frame.width * 0.3) * perPoint),
                                  y: Int(frame.midY * perPoint))!.usingColorSpace(.sRGB)!
        return color.redComponent > 0.6 && color.greenComponent < 0.45
    }

    @Test(arguments: Module.allCases, [false, true])
    func theCrossShowsOnlyWhileThePointerIsThere(widget: Module, compact: Bool) {
        let (idlePanel, idle) = render(widget: widget, compact: compact, hovering: false)
        #expect(!showsCross(idle, panel: idlePanel, compact: compact))
        let (hoverPanel, hover) = render(widget: widget, compact: compact, hovering: true)
        #expect(showsCross(hover, panel: hoverPanel, compact: compact))
    }
}
