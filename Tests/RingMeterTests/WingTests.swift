import AppKit
import Testing
@testable import RingMeter

struct WingLayoutTests {
    private func layouts() -> [WingLayout] {
        var all: [WingLayout] = []
        for widget in Module.allCases {
            for live in [true, false] where widget == .remote || live {
                for side in [WingLayout.Side.both, .left, .right] {
                    for above in [false, true] {
                        all.append(WingLayout(widget: widget, live: live, side: side, hostAbove: above, scale: 1))
                    }
                }
            }
        }
        return all
    }

    @Test func nothingOverlapsOrSticksOut() {
        for layout in layouts() {
            #expect(layout.panel.size == CompactLayout.size)
            let whole = CGRect(origin: .zero, size: layout.size)
            for (i, part) in layout.parts.enumerated() {
                #expect(whole.contains(part))
                #expect(layout.parts.dropFirst(i + 1).allSatisfy { !$0.intersects(part) })
            }
        }
    }

    @Test func cpuIsOnTheLeftAndRamOnTheRight() {
        let layout = WingLayout(widget: .local, live: true, side: .both, hostAbove: false, scale: 1)
        #expect(layout.cpu!.maxX <= layout.panel.minX)
        #expect(layout.ram!.minX >= layout.panel.maxX)
        #expect(layout.host == nil)
    }

    @Test func withoutAReadingThereAreNoWingsOnlyTheHostAndItsStatus() {
        let waiting = WingLayout(widget: .remote, live: false, side: .both, hostAbove: false, scale: 1)
        let live = WingLayout(widget: .remote, live: true, side: .both, hostAbove: false, scale: 1)
        #expect(waiting.cpu == nil && waiting.ram == nil)
        #expect(waiting.host!.height > live.host!.height)
    }
}

@MainActor
struct WingWindowTests {
    private func panel(_ widget: Module, at x: CGFloat? = nil) -> FloatingPanel {
        let panel = FloatingPanel(widget: widget, scale: 1, compact: true)
        panel.isMouseDown = { false }
        let visible = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrameOrigin(NSPoint(x: x ?? visible.minX + 200, y: visible.minY + 200))
        return panel
    }

    @Test(arguments: Module.allCases)
    func hoveringGrowsTheWindowAndTheBarsStayPut(widget: Module) {
        let panel = panel(widget)
        let rest = panel.frame
        panel.state.isHovering = true
        #expect(panel.frame.width > rest.width)
        #expect(panel.restFrame == rest)
        panel.state.isHovering = false
        #expect(panel.frame == rest)
    }

    @Test func atTheScreensRightEdgeBothWingsOpenToTheLeft() {
        let visible = NSScreen.main?.visibleFrame ?? .zero
        let panel = panel(.local, at: visible.maxX - CompactLayout.size.width)
        panel.state.isHovering = true
        #expect(panel.frame.maxX <= visible.maxX)
        #expect(panel.state.wings?.side == .left)
    }

    @Test func theRoomFollowsTheRemotesStatus() {
        let panel = panel(.remote)
        panel.isLive = false
        panel.state.isHovering = true
        #expect(panel.state.wings?.cpu == nil)
        panel.isLive = true
        #expect(panel.state.wings?.cpu != nil)
    }

    @Test func theSavedPositionNeverIncludesTheWings() {
        let name = "RingMeterTests.\(UUID().uuidString)"
        defer { NSWindow.removeFrame(usingName: name) }
        let panel = panel(.local)
        panel.restorePosition(name: name) {}
        let rest = panel.frame
        panel.state.isHovering = true
        let saved = FloatingPanel(widget: .local, scale: 1, compact: true)
        #expect(saved.setFrameUsingName(name))
        #expect(saved.frame == rest)
    }

    @Test func minimizedWidgetsGrowButFullOnesDoNot() {
        let full = FloatingPanel(widget: .local, scale: 1, compact: false)
        full.isMouseDown = { false }
        let before = full.frame
        full.state.isHovering = true
        #expect(full.frame == before)
    }

    @Test func expandingAHoveredWidgetStartsFromTheBarsNotTheWings() {
        let panel = panel(.local)
        let rest = panel.frame
        panel.state.isHovering = true
        panel.setCompact(false)
        #expect(panel.frame.maxY == rest.maxY)
        #expect(panel.frame.width == WidgetLayout.widget.width)
        #expect(panel.state.wings == nil)
    }
}
