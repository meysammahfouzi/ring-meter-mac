import SwiftUI
import AppKit

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// How much the widget is currently scaled (1 = 100%). Lets small text stay readable.
private struct WidgetScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var widgetScale: CGFloat {
        get { self[WidgetScaleKey.self] }
        set { self[WidgetScaleKey.self] = newValue }
    }
}

/// Font size that grows as the widget shrinks, so small labels stay about 9 pt on screen.
func legibleSize(_ base: CGFloat, scale: CGFloat, cap: CGFloat) -> CGFloat {
    min(cap, max(base, 9 / max(scale, 0.01)))
}

/// Text and icon colors that stay readable on the panel: light ink on the dark solid panel
/// and on dark glass, dark ink on light glass.
struct Ink {
    let strong: Color   // main text and icons
    let soft: Color     // secondary text
    let faint: Color    // small titles

    static func current(glass: Bool, scheme: ColorScheme) -> Ink {
        if glass && scheme == .light {
            return Ink(strong: Color(hex: 0x16222E), soft: Color(hex: 0x34465A), faint: Color(hex: 0x4E6277))
        }
        return Ink(strong: Color(hex: 0xE8F1FB), soft: Color(hex: 0xC3D2E0), faint: Color(hex: 0xA9BBCD))
    }
}

/// Sizes at 100%. The drop-down panel sits under the widget when it is open.
enum WidgetLayout {
    static let widget = CGSize(width: 338, height: 176)
    static let trayGap: CGFloat = 8
    /// Height of each of the two drop-down panels (CPU, then RAM).
    static let trayHeight: CGFloat = 120

    /// Heights of the stacked panels, top to bottom: this Mac's widget, its two drop-down
    /// panels (when open), then the remote machine's widget.
    static func rows(local: Bool, remote: Bool, tray: Bool) -> [CGFloat] {
        var rows: [CGFloat] = []
        if local {
            rows.append(widget.height)
            if tray { rows += [trayHeight, trayHeight] }
        }
        if remote { rows.append(widget.height) }
        return rows
    }

    /// Total height at 100% of the stack above, with a gap between panels.
    static func stackHeight(local: Bool, remote: Bool, tray: Bool) -> CGFloat {
        let rows = rows(local: local, remote: remote, tray: tray)
        return rows.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * trayGap
    }
}

/// Scales the whole widget to fit the window and provides the right-click menu.
struct ScaledMeter: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: ProcessMonitor

    private var trayOpen: Bool { monitor.isOpen && settings.showLocal }

    private var baseSize: CGSize {
        CGSize(
            width: WidgetLayout.widget.width,
            height: WidgetLayout.stackHeight(
                local: settings.showLocal, remote: settings.remoteHost != nil, tray: trayOpen
            )
        )
    }
    private let sizes: [Double] = [0.3, 0.4, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        GeometryReader { geo in
            let scale = max(geo.size.width / baseSize.width, 0.01)
            VStack(spacing: WidgetLayout.trayGap) {
                if settings.showLocal {
                    MeterView(host: nil)
                        .frame(width: WidgetLayout.widget.width, height: WidgetLayout.widget.height)
                    if trayOpen {
                        ProcessTray().transition(.identity)
                    }
                }
                if let host = settings.remoteHost {
                    MeterView(host: host)
                        .frame(width: WidgetLayout.widget.width, height: WidgetLayout.widget.height)
                }
            }
                .frame(width: baseSize.width, height: baseSize.height, alignment: .top)
                .environment(\.widgetScale, scale)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .transaction { $0.animation = nil }   // the window resizes; no SwiftUI fade on top of it
                .contextMenu {
                    Menu("Size") {
                        ForEach(sizes, id: \.self) { size in
                            // A Toggle shows the native checkmark next to the current size.
                            Toggle("\(Int(size * 100))%", isOn: Binding(
                                get: { abs(Double(scale) - size) < 0.02 },
                                set: { _ in
                                    NSApp.windows.compactMap { $0 as? FloatingPanel }.first?.setScale(CGFloat(size))
                                }
                            ))
                        }
                    }
                    Menu("Show") {
                        let aliases = SSHConfig.hostAliases()
                        // Tick this Mac, one remote machine, or both. At least one stays ticked.
                        Toggle("This Mac", isOn: Binding(
                            get: { settings.showLocal },
                            set: { on in
                                if on || settings.remoteHost != nil { settings.showLocal = on }
                            }
                        ))
                        ForEach(aliases, id: \.self) { alias in
                            Toggle(alias, isOn: Binding(
                                get: { settings.remoteHost == alias },
                                set: { on in
                                    if on {
                                        settings.remoteHost = alias
                                    } else if settings.remoteHost == alias {
                                        settings.remoteHost = nil
                                        settings.showLocal = true
                                    }
                                }
                            ))
                        }
                        if aliases.isEmpty {
                            Text("No hosts in ~/.ssh/config")
                        }
                    }
                    Toggle("Glass background", isOn: $settings.glass)
                    Divider()
                    Button("Quit Ring Meter") { NSApp.terminate(nil) }
                }
        }
    }
}

/// Dark rounded panel holding the CPU and RAM rings (glossy blue).
struct MeterView: View {
    @EnvironmentObject var sampler: SystemSampler
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var remote: RemoteSampler
    /// The remote machine this widget shows, or nil for this Mac.
    let host: String?

    var body: some View {
        HStack(spacing: 14) {
            if let host {
                RingGauge(value: remote.cpu, label: "CPU", host: host, status: remote.state)
                RingGauge(value: remote.ram, label: "RAM", host: host, status: remote.state)
            } else {
                RingGauge(value: sampler.cpu, label: "CPU")
                RingGauge(value: sampler.ram, label: "RAM")
            }
        }
        .padding(14)
        .background(PanelBackground())
        .overlay(alignment: .bottom) {
            if host == nil { TrayToggle() }
        }
        .fixedSize()
    }
}

/// Lit-segment color by load: blue below 70%, amber from 70%, red from 90%.
enum LoadTone {
    case normal, warm, hot

    init(value: Double) {
        self = value >= 0.9 ? .hot : (value >= 0.7 ? .warm : .normal)
    }

    var colors: (top: UInt32, mid: UInt32, bottom: UInt32, edge: UInt32) {
        switch self {
        case .normal: return (0xD9EEFF, 0x8CC4F7, 0x5AA2EC, 0x1E4B7D)
        case .warm:   return (0xFFF1CC, 0xFBC24A, 0xE39A12, 0x7A5200)
        case .hot:    return (0xFFD9D6, 0xF77B72, 0xDB3B30, 0x7A1E18)
        }
    }
}

/// One round gauge: a recessed well with 26 glossy pill segments on a 270 degree arc.
struct RingGauge: View {
    let value: Double
    let label: String
    /// Set for a remote machine: its name, and whether there is a fresh reading.
    var host: String? = nil
    var status: RemoteSampler.State = .live

    @Environment(\.widgetScale) private var widgetScale
    @EnvironmentObject private var settings: AppSettings

    /// The CPU / RAM label grows as the widget shrinks, so it stays about 9 pt on screen.
    private var labelSize: CGFloat {
        legibleSize(13, scale: widgetScale, cap: 26)
    }

    private let segmentCount = 26
    private let sweep = 270.0
    private let wellSize: CGFloat = 148
    private let segmentWidth: CGFloat = 7
    private let segmentLength: CGFloat = 17
    private let outerRadius: CGFloat = 62

    private var live: Bool { status == .live }

    private var statusText: String {
        switch status {
        case .noHost:      return "NO HOST"
        case .connecting:  return "CONNECTING"
        case .live:        return ""
        case .unreachable: return "OFFLINE"
        case .authFailed:  return "AUTH FAILED"
        case .timedOut:    return "TIMED OUT"
        }
    }

    private var tone: LoadTone {
        switch status {
        case .live: return LoadTone(value: value)
        case .connecting, .noHost: return .normal
        default: return .hot
        }
    }

    private var litCount: Int {
        live ? Int((min(1, max(0, value)) * Double(segmentCount)).rounded()) : 0
    }

    var body: some View {
        ZStack {
            well

            ForEach(0..<segmentCount, id: \.self) { index in
                SegmentPill(on: index < litCount, tone: tone)
                    .frame(width: segmentWidth, height: segmentLength)
                    .offset(y: -(outerRadius - segmentLength / 2))
                    .frame(width: wellSize, height: wellSize)
                    .rotationEffect(.degrees(
                        -sweep / 2 + Double(index) * sweep / Double(segmentCount - 1)
                    ))
                    .animation(.easeOut(duration: 0.25), value: litCount)
            }

            if live {
                Text("\(Int((min(1, max(0, value)) * 100).rounded()))")
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(Color(hex: 0xE8F1FB))
            } else {
                Text(statusText)
                    .font(.system(size: 13, weight: .bold))
                    .tracking(0.8)
                    .multilineTextAlignment(.center)
                    .foregroundColor(Color(hex: 0xE8F1FB).opacity(0.7))
                    .frame(width: 70)
            }

            Text(host.map { "\(label) · \($0)" } ?? label)
                .font(.system(size: labelSize, weight: .semibold))
                .tracking(1.2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundColor(Color(hex: 0xC3D2E0))
                .frame(width: 100)
                .offset(y: 54)
        }
        .frame(width: wellSize, height: wellSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(live ? "\(label) \(Int((value * 100).rounded())) percent" : "\(label) \(statusText)")
    }

    private var well: some View {
        Circle()
            .fill(RadialGradient(
                colors: settings.glass
                    ? [Color(hex: 0x2C2C2C, opacity: 0.55), Color(hex: 0x141414, opacity: 0.72)]
                    : [Color(hex: 0x323232), Color(hex: 0x242424)],
                center: UnitPoint(x: 0.5, y: 0.35),
                startRadius: 0, endRadius: 110
            ))
            .overlay(
                // soft inner shadow along the top edge
                Circle()
                    .stroke(Color.black.opacity(0.7), lineWidth: 6)
                    .blur(radius: 4)
                    .offset(y: 3)
                    .clipShape(Circle())
            )
            .overlay(
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
    }
}

/// A single glossy pill. The top edge faces outward when rotated onto the ring.
struct SegmentPill: View {
    let on: Bool
    var tone: LoadTone = .normal

    private var gradient: Gradient {
        if on {
            let c = tone.colors
            return Gradient(stops: [
                .init(color: Color(hex: c.top), location: 0),
                .init(color: Color(hex: c.mid), location: 0.45),
                .init(color: Color(hex: c.bottom), location: 1)
            ])
        }
        return Gradient(stops: [
            .init(color: Color(hex: 0x66727D), location: 0),
            .init(color: Color(hex: 0x47515B), location: 1)
        ])
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(LinearGradient(gradient: gradient, startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(
                        on ? Color(hex: tone.colors.edge, opacity: 0.55) : Color.black.opacity(0.35),
                        lineWidth: 1
                    )
            )
            .overlay(alignment: .top) {
                Capsule()
                    .fill(Color.white.opacity(on ? 0.6 : 0.18))
                    .frame(height: 1)
                    .padding(.horizontal, 2)
                    .padding(.top, 1)
            }
    }
}

/// The shiny parts of the glass panel: a soft highlight over the top half,
/// a faint diagonal streak of light and a little shade along the bottom.
/// Drawn behind the rings, so it never washes them out.
struct GlassSheen: View {
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        ZStack {
            shape.fill(LinearGradient(
                colors: [Color.white.opacity(0.30), Color.white.opacity(0)],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.55)
            ))
            shape.fill(LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0), location: 0.30),
                    .init(color: Color.white.opacity(0.14), location: 0.46),
                    .init(color: Color.white.opacity(0), location: 0.62)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
            shape.fill(LinearGradient(
                colors: [Color.black.opacity(0), Color.black.opacity(0.10)],
                startPoint: UnitPoint(x: 0.5, y: 0.6),
                endPoint: .bottom
            ))
        }
        .allowsHitTesting(false)
    }
}


/// The rounded panel look (solid or glass) shared by the widget and the drop-down panel.
struct PanelBackground: View {
    @EnvironmentObject var settings: AppSettings
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        ZStack {
            shape.fill(LinearGradient(
                colors: settings.glass
                    ? [Color.white.opacity(0.16), Color.white.opacity(0.05)]
                    : [Color(hex: 0x454545), Color(hex: 0x363636)],
                startPoint: .top, endPoint: .bottom
            ))
            if settings.glass {
                GlassSheen()
            }
            shape.stroke(settings.glass ? Color.clear : Color(hex: 0x2A2A2A), lineWidth: 1)
            if settings.glass {
                // Rim light: bright along the top edge, fading toward the bottom.
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.80), Color.white.opacity(0.22)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 1.5
                )
            }
        }
    }
}

/// Small arrow on the bottom edge of the widget. It opens and closes the list of top apps,
/// and lights up amber or red when CPU or RAM is running high.
struct TrayToggle: View {
    @EnvironmentObject var sampler: SystemSampler
    @EnvironmentObject var monitor: ProcessMonitor
    @EnvironmentObject var settings: AppSettings
    @Environment(\.colorScheme) private var scheme

    private var tint: Color {
        let lightGlass = settings.glass && scheme == .light
        switch LoadTone(value: max(sampler.cpu, sampler.ram)) {
        case .normal: return Ink.current(glass: settings.glass, scheme: scheme).strong.opacity(0.65)
        case .warm:   return lightGlass ? Color(hex: 0xC77700) : Color(hex: LoadTone.warm.colors.mid)
        case .hot:    return lightGlass ? Color(hex: 0xC62F25) : Color(hex: LoadTone.hot.colors.mid)
        }
    }

    var body: some View {
        Button {
            monitor.toggle()
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 15, weight: .heavy))
                .foregroundColor(tint)
                .rotationEffect(.degrees(monitor.isOpen ? 180 : 0))
                .frame(width: 56, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 0)
        .help(monitor.isOpen ? "Hide top apps" : "Show top apps")
    }
}

/// The drop-down: one panel with the apps using the most CPU, and one below it for memory.
struct ProcessTray: View {
    @EnvironmentObject var monitor: ProcessMonitor

    var body: some View {
        VStack(spacing: WidgetLayout.trayGap) {
            ProcessPanel(title: "CPU", rows: monitor.topCPU) { String(format: "%.0f%%", $0.cpu) }
            ProcessPanel(title: "RAM", rows: monitor.topMemory) { usage in
                usage.memoryMB >= 1024
                    ? String(format: "%.1f GB", usage.memoryMB / 1024)
                    : String(format: "%.0f MB", usage.memoryMB)
            }
        }
    }
}

/// One full-width panel: a title and the top three apps with their value on the right.
struct ProcessPanel: View {
    let title: String
    let rows: [ProcessUsage]
    let value: (ProcessUsage) -> String

    @Environment(\.widgetScale) private var widgetScale
    @EnvironmentObject var settings: AppSettings
    @Environment(\.colorScheme) private var scheme

    private var ink: Ink { .current(glass: settings.glass, scheme: scheme) }
    private var textSize: CGFloat { legibleSize(15, scale: widgetScale, cap: 18) }
    private var titleSize: CGFloat { legibleSize(11.5, scale: widgetScale, cap: 14) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: titleSize, weight: .bold))
                .tracking(1.4)
                .foregroundColor(ink.faint)
            if rows.isEmpty {
                Text("Measuring…")
                    .font(.system(size: textSize))
                    .foregroundColor(ink.faint)
            } else {
                ForEach(rows) { usage in
                    HStack(spacing: 8) {
                        Text(usage.name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 6)
                        Text(value(usage))
                            .monospacedDigit()
                            .foregroundColor(ink.strong)
                    }
                    .font(.system(size: textSize, weight: .semibold))
                    .foregroundColor(ink.strong)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(width: WidgetLayout.widget.width, height: WidgetLayout.trayHeight, alignment: .topLeading)
        .background(PanelBackground())
    }
}
