import SwiftUI

/// Sizes and places for the minimized widget, in widget points at 100%, top-left origin.
enum CompactLayout {
    static let size = CGSize(width: 96, height: 176)
    static let cornerRadius: CGFloat = 20

    static let valueTop: CGFloat = 38
    static let valueHeight: CGFloat = 14
    static let barTop: CGFloat = 52
    static let labelGap: CGFloat = 2
    static let labelHeight: CGFloat = 16
    static let hostHeight: CGFloat = 13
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

    static func litCount(value: Double) -> Int {
        Int((min(1, max(0, value)) * Double(segmentCount)).rounded())
    }

    /// Where the hover buttons go: first "expand", then "close".
    static func buttonFrames(scale: CGFloat) -> [CGRect] {
        let d = HoverControlLayout.diameter(scale: scale)
        return [-16, 16].map { CGRect(x: size.width / 2 + $0 - d / 2, y: 21 - d / 2, width: d, height: d) }
    }
}

/// The small form of a widget: CPU and RAM as two vertical bars. Pointing at it shows the
/// percentages (or why there are none), the host's name, and buttons to expand or close.
struct CompactView: View {
    let widget: Module

    @EnvironmentObject private var sampler: SystemSampler
    @EnvironmentObject private var remote: RemoteSampler
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var window: WindowState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetScale) private var widgetScale

    private var ink: Ink { .current(glass: settings.glass, scheme: scheme) }
    private var textSize: CGFloat { legibleSize(11, scale: widgetScale, cap: 13) }
    private var status: RemoteSampler.State { widget == .remote ? remote.state : .live }
    private var live: Bool { status == .live }
    private var cpu: Double { widget == .remote ? remote.cpu : sampler.cpu }
    private var ram: Double { widget == .remote ? remote.ram : sampler.ram }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            values
                .frame(height: CompactLayout.valueHeight)
                .padding(.top, CompactLayout.valueTop)
                .reveal(window.isHovering)
            VStack(spacing: 0) {
                HStack(spacing: CompactLayout.columnSpacing) {
                    column("CPU", value: cpu)
                    column("RAM", value: ram)
                }
                if widget == .remote {
                    Text(settings.remoteHost ?? "")
                        .font(.system(size: textSize * 0.85, weight: .semibold))
                        .foregroundColor(ink.soft)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(width: CompactLayout.size.width - 12, height: CompactLayout.hostHeight)
                        .opacity(window.isHovering ? 1 : 0)
                }
            }
            .padding(.top, CompactLayout.barTop)
        }
        .frame(width: CompactLayout.size.width, height: CompactLayout.size.height)
        .background(PanelBackground(cornerRadius: CompactLayout.cornerRadius))
        .overlay(alignment: .topLeading) { buttons }
    }

    @ViewBuilder private var values: some View {
        if live {
            HStack(spacing: CompactLayout.columnSpacing) {
                ForEach(Array([cpu, ram].enumerated()), id: \.offset) { _, value in
                    Text("\(Int((min(1, max(0, value)) * 100).rounded()))%")
                        .frame(width: CompactLayout.columnWidth)
                }
            }
            .font(.system(size: textSize, weight: .bold))
            .monospacedDigit()
            .foregroundColor(ink.strong)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        } else {
            Text(status.text)
                .font(.system(size: textSize * 0.9, weight: .bold))
                .foregroundColor(ink.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: CompactLayout.size.width - 8)
        }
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
