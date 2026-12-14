import SwiftUI

/// Sizes and places for the minimized widget, in widget points at 100%, top-left origin.
enum CompactLayout {
    static let width: CGFloat = 96
    static let cornerRadius: CGFloat = 20

    static let barTop: CGFloat = 10
    static let labelGap: CGFloat = 2
    static let labelHeight: CGFloat = 20
    static let bottomInset: CGFloat = 8
    static let columnWidth: CGFloat = 36
    static let columnSpacing: CGFloat = 6

    static let segmentCount = 12
    static let segmentSize = CGSize(width: 22, height: 5.5)
    static let segmentGap: CGFloat = 1.5
    static let trackPadding: CGFloat = 4

    /// Height of a bar's recessed track, pills and padding included.
    static var barHeight: CGFloat {
        CGFloat(segmentCount) * segmentSize.height + CGFloat(segmentCount - 1) * segmentGap + 2 * trackPadding
    }

    /// Just the bars and their labels. The buttons lie over the bars, and the readings
    /// slide out beside the panel (see `WingLayout`).
    static var size: CGSize {
        CGSize(width: width, height: (barTop + barHeight + labelGap + labelHeight + bottomInset).rounded(.up))
    }

    static func litCount(value: Double) -> Int {
        Int((min(1, max(0, value)) * Double(segmentCount)).rounded())
    }

    /// Where the hover buttons go: first "expand", then "close".
    static func buttonFrames(scale: CGFloat) -> [CGRect] {
        let d = HoverControlLayout.diameter(scale: scale)
        return [-16, 16].map { CGRect(x: width / 2 + $0 - d / 2, y: 21 - d / 2, width: d, height: d) }
    }
}

/// The small form of a widget: CPU and RAM as two vertical bars, with buttons to expand or
/// close on hover.
struct CompactView: View {
    let widget: Module

    @EnvironmentObject private var sampler: SystemSampler
    @EnvironmentObject private var remote: RemoteSampler
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var window: WindowState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetScale) private var widgetScale

    private var ink: Ink { .current(glass: settings.glass, scheme: scheme) }
    private var textSize: CGFloat { legibleSize(11, scale: widgetScale, cap: 17) }
    private var status: RemoteSampler.State { widget == .remote ? remote.state : .live }
    private var live: Bool { status == .live }
    private var cpu: Double { widget == .remote ? remote.cpu : sampler.cpu }
    private var ram: Double { widget == .remote ? remote.ram : sampler.ram }

    var body: some View {
        HStack(spacing: CompactLayout.columnSpacing) {
            column("CPU", value: cpu)
            column("RAM", value: ram)
        }
        .padding(.top, CompactLayout.barTop)
        .frame(width: CompactLayout.size.width, height: CompactLayout.size.height, alignment: .top)
        .background(PanelBackground(cornerRadius: CompactLayout.cornerRadius))
        .overlay(alignment: .topLeading) { buttons }
    }

    private func column(_ label: String, value: Double) -> some View {
        let lit = live ? CompactLayout.litCount(value: value) : 0
        let tone = LoadTone(value: value)
        return VStack(spacing: CompactLayout.labelGap) {
            VStack(spacing: CompactLayout.segmentGap) {
                ForEach((0..<CompactLayout.segmentCount).reversed(), id: \.self) { index in
                    SegmentPill(on: index < lit, tone: tone)
                        .frame(width: CompactLayout.segmentSize.width, height: CompactLayout.segmentSize.height)
                        .animation(.easeOut(duration: 0.25), value: lit)
                }
            }
            .padding(CompactLayout.trackPadding)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(hex: 0x1E1E1E, opacity: settings.glass ? 0.6 : 1))
            )
            Text(label)
                .font(.system(size: textSize, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundColor(ink.soft)
                .frame(height: CompactLayout.labelHeight)
        }
        .frame(width: CompactLayout.columnWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(live ? "\(label) \(Int((value * 100).rounded())) percent" : "\(label) \(status.text)")
    }

    private var buttons: some View {
        let frames = CompactLayout.buttonFrames(scale: widgetScale)
        return ZStack(alignment: .topLeading) {
            Color.clear
            // Opaque, so it reads on top of whatever is behind the panel's glass.
            CircleButton(symbolName: "arrow.up.left.and.arrow.down.right", size: frames[0].width,
                         fill: Color(hex: 0xC3D2E0), symbol: Color(hex: 0x10202F),
                         label: "Expand") { settings.setCompact(widget, false) }
                .reveal(window.isHovering)
                .offset(x: frames[0].minX, y: frames[0].minY)
            CloseButton(widget: widget, size: frames[1].width)
                .reveal(window.isHovering, order: 1)
                .offset(x: frames[1].minX, y: frames[1].minY)
        }
        .allowsHitTesting(window.isHovering)
    }
}

/// Where the readings slide out to around the minimized widget: CPU on its left, RAM on its
/// right and, for a remote machine, the host's name below. Widget points at 100%, top-left origin.
struct WingLayout: Equatable {
    /// Where the percentages go. Next to a screen edge both go to the other side, one above the other.
    enum Side { case both, left, right }

    static let wing = CGSize(width: 48, height: 28)
    static let gap: CGFloat = 4
    static let hostLine: CGFloat = 22
    static let cornerRadius: CGFloat = 10

    /// How far the window reaches past the panel on one side.
    static var reach: CGFloat { wing.width + gap }

    static func hostHeight(live: Bool) -> CGFloat { live ? hostLine : 2 * hostLine }

    let side: Side
    let scale: CGFloat
    let size: CGSize
    let panel: CGRect
    let cpu: CGRect?
    let ram: CGRect?
    /// The host's name, with the status under it while there is no reading.
    let host: CGRect?

    init(widget: Module, live: Bool, side: Side, hostAbove: Bool, scale: CGFloat) {
        self.side = side
        self.scale = scale
        let bars = CompactLayout.size
        let left = live && side != .right ? Self.reach : 0
        let right = live && side != .left ? Self.reach : 0
        let below = widget == .remote ? Self.hostHeight(live: live) : 0
        let top = widget == .remote && hostAbove ? below + Self.gap : 0
        let panel = CGRect(x: left, y: top, width: bars.width, height: bars.height)
        self.panel = panel
        size = CGSize(width: left + bars.width + right,
                      height: bars.height + (widget == .remote ? below + Self.gap : 0))
        host = widget == .remote
            ? CGRect(x: panel.minX, y: hostAbove ? 0 : panel.maxY + Self.gap, width: bars.width, height: below)
            : nil

        guard live else {
            cpu = nil
            ram = nil
            return
        }
        let middle = panel.minY + CompactLayout.barTop + CompactLayout.barHeight / 2
        func rect(x: CGFloat, y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: Self.wing) }
        let after = panel.maxX + Self.gap
        if side == .both {
            cpu = rect(x: 0, y: middle - Self.wing.height / 2)
            ram = rect(x: after, y: middle - Self.wing.height / 2)
        } else {
            let x = side == .left ? 0 : after
            cpu = rect(x: x, y: middle - Self.wing.height - Self.gap / 2)
            ram = rect(x: x, y: middle + Self.gap / 2)
        }
    }

    var parts: [CGRect] { [panel, cpu, ram, host].compactMap { $0 } }
}

/// The readings around a hovered minimized widget, sliding out from under it.
struct WingsView: View {
    let layout: WingLayout

    @EnvironmentObject private var sampler: SystemSampler
    @EnvironmentObject private var remote: RemoteSampler
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var window: WindowState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetScale) private var widgetScale

    private var ink: Ink { .current(glass: settings.glass, scheme: scheme) }
    private var textSize: CGFloat { legibleSize(12, scale: widgetScale, cap: 17) }
    /// The host's name and status are only in the remote's layout.
    private var isRemote: Bool { layout.host != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let rect = layout.cpu {
                reading("CPU", isRemote ? remote.cpu : sampler.cpu, in: rect)
            }
            if let rect = layout.ram {
                reading("RAM", isRemote ? remote.ram : sampler.ram, in: rect)
            }
            if let rect = layout.host {
                VStack(spacing: 0) {
                    Text(settings.remoteHost ?? "")
                        .truncationMode(.middle)
                        .frame(height: WingLayout.hostLine)
                    if rect.height > WingLayout.hostLine {
                        Text(remote.state.text)
                            .foregroundColor(ink.soft)
                            .frame(height: WingLayout.hostLine)
                    }
                }
                .font(.system(size: textSize * 0.9, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundColor(ink.strong)
                .padding(.horizontal, 4)
                .modifier(Wing(rect: rect))
                .reveal(window.isHovering, from: CGSize(width: 0, height: rect.minY > layout.panel.minY ? -12 : 12))
                .offset(x: rect.minX, y: rect.minY)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    private func reading(_ label: String, _ value: Double, in rect: CGRect) -> some View {
        let percent = Int((min(1, max(0, value)) * 100).rounded())
        return Text("\(percent)%")
            .font(.system(size: textSize, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundColor(ink.strong)
            .padding(.horizontal, 3)
            .modifier(Wing(rect: rect))
            .reveal(window.isHovering, from: CGSize(width: rect.minX < layout.panel.minX ? 16 : -16, height: 0))
            .offset(x: rect.minX, y: rect.minY)
            .accessibilityLabel("\(label) \(percent) percent")
    }

    /// The same panel as the widget's, small.
    private struct Wing: ViewModifier {
        let rect: CGRect

        func body(content: Content) -> some View {
            content
                .frame(width: rect.width, height: rect.height)
                .background(PanelBackground(cornerRadius: WingLayout.cornerRadius))
        }
    }
}
