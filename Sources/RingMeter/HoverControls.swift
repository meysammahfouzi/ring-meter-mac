import SwiftUI
import AppKit

/// Size and place of the corner buttons, in widget points at 100%.
enum HoverControlLayout {
    static let topInset: CGFloat = 8
    static let trailingInset: CGFloat = 10
    static let spacing: CGFloat = 6

    /// 20 pt, growing on a small widget so it stays clickable.
    static func diameter(scale: CGFloat) -> CGFloat {
        min(26, max(20, 12 / max(scale, 0.01)))
    }
}

/// The two buttons in a full widget's top-right corner, shown while the mouse is over it:
/// "−" minimizes it, the red cross closes it (or quits, if it is the only one).
struct HoverControls: View {
    let widget: Module

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var window: WindowState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetScale) private var widgetScale

    private var ink: Ink { .current(glass: settings.glass, scheme: scheme) }

    var body: some View {
        let size = HoverControlLayout.diameter(scale: widgetScale)
        HStack(spacing: HoverControlLayout.spacing) {
            CircleButton(symbolName: "minus", size: size, fill: ink.strong.opacity(0.18), symbol: ink.strong,
                         label: "Minimize") { settings.setCompact(widget, true) }
                .reveal(window.isHovering, order: 1)
            CloseButton(widget: widget, size: size)
                .reveal(window.isHovering)
        }
        .padding(.top, HoverControlLayout.topInset)
        .padding(.trailing, HoverControlLayout.trailingInset)
        .allowsHitTesting(window.isHovering)
    }
}

/// A round button with a symbol on it.
struct CircleButton: View {
    let symbolName: String
    let size: CGFloat
    let fill: Color
    let symbol: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: size * 0.55, weight: .heavy))
                .foregroundColor(symbol)
                .frame(width: size, height: size)
                .background(Circle().fill(fill).shadow(color: .black.opacity(0.35), radius: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The red cross: closes this widget, or quits if it is the only one.
struct CloseButton: View {
    let widget: Module
    let size: CGFloat

    @EnvironmentObject private var settings: AppSettings

    private var label: String {
        guard settings.widgets.count > 1 else { return "Quit Ring Meter" }
        return "Close \(widget == .local ? "This Mac" : settings.remoteHost ?? "")"
    }

    var body: some View {
        CircleButton(symbolName: "xmark", size: size, fill: Color(hex: LoadTone.hot.colors.bottom), symbol: .white,
                     label: label) {
            settings.close(widget) { NSApp.terminate(nil) }
        }
    }
}
