import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

/// Design tokens (docs/DESIGN.md). Apple's dark system palette: true black, grey cards with no
/// outlines, one accent (yellow) for actions and progress, semantic colours for meaning only.
enum T {
    // Surfaces
    static let bg = Color.black                         // systemBackground (dark)
    static let surface = Color(hex: 0x1C1C1E)           // card / grouped cell
    static let surface2 = Color(hex: 0x2C2C2E)          // fills inside a card, tracks, inputs
    static let surface3 = Color(hex: 0x3A3A3C)          // pressed / selected fill
    static let line = Color(hex: 0x38383A)              // separators and chart grid only, never card borders
    // Text
    static let fg = Color.white                         // label
    static let muted = Color(hex: 0x98989F)             // secondaryLabel
    static let dim = Color(hex: 0x636366)               // tertiaryLabel
    // Accent: the one brand colour, for primary buttons, progress and the current thing
    static let accent = Color(hex: 0xFFD60A)            // systemYellow (dark)
    static let accentInk = Color.black
    static let accentSoft = Color(hex: 0xFFD60A, alpha: 0.16)
    // Meaning
    static let good = Color(hex: 0x30D158)              // systemGreen: done, on target
    static let warn = Color(hex: 0xFF9F0A)              // systemOrange: close / at risk
    static let bad = Color(hex: 0xFF453A)               // systemRed: over limit, penalty
    // Categories (charts, plan bar, legends only)
    static let grow = Color(hex: 0x64D2FF)              // systemCyan: learning / growth
    static let brand = Color(hex: 0xFF375F)             // systemPink: personal brand
    static let pages = Color(hex: 0xBF5AF2)             // systemPurple: theme pages
    static let rest = Color(hex: 0x636366)
    // Shape
    static let radius: CGFloat = 20                     // cards (use .continuous)
    static let radiusSmall: CGFloat = 12                // buttons, inputs, inner tiles

    /// Big headings and hero numbers: SF Pro bold. Sizes are scaled from the old poster font so
    /// call sites keep their visual size. Use `number` for large figures.
    static func display(_ size: CGFloat) -> Font { .system(size: (size * 0.8).rounded(), weight: .bold) }
    /// Large figures (scores, money, hours): SF Pro Rounded, like Apple Fitness.
    static func number(_ size: CGFloat, _ w: Font.Weight = .semibold) -> Font { .system(size: size, weight: w, design: .rounded) }
    /// Body text. Maps the old point sizes to Dynamic Type text styles so text follows the
    /// iPhone's text-size setting.
    static func body(_ size: CGFloat, _ w: Font.Weight = .regular) -> Font {
        let style: Font.TextStyle =
            size <= 11 ? .caption2 : size <= 12.5 ? .caption : size <= 13.5 ? .footnote :
            size <= 15.5 ? .subheadline : size <= 16.5 ? .callout : size <= 18 ? .body :
            size <= 21 ? .title3 : size <= 25 ? .title2 : size <= 30 ? .title : .largeTitle
        return .system(style, weight: w)
    }
}

/// A grouped card: grey surface, continuous corners, no outline.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

/// Small secondary heading above a group of content (sentence case, like iOS Settings headers).
struct Label11: View {
    let text: String
    var color: Color = T.muted
    init(_ text: String, color: Color = T.muted) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.system(.footnote, weight: .semibold)).foregroundStyle(color)
    }
}

/// Section title above cards ("Top 3", "Last 7 days"), with an optional trailing control.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(.title3, weight: .bold)).foregroundStyle(T.fg)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 4)
    }
}
extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) { self.title = title; self.trailing = EmptyView() }
}

/// Thin capsule progress bar.
struct Bar: View {
    var value: Double          // 0...1
    var color: Color = T.accent
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(T.surface2)
                Capsule().fill(color).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: value)
    }
}

/// Full-width primary action: accent fill, black label (one per screen area).
struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color = T.accent
    var ink: Color = T.accentInk
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, weight: .semibold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Secondary action: grey fill, white label.
struct SecondaryButtonStyle: ButtonStyle {
    var fullWidth = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(T.fg)
            .padding(.horizontal, 16)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background(configuration.isPressed ? T.surface3 : T.surface2,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

func fmtNum(_ v: Double, _ maxFrac: Int = 1) -> String {
    let f = NumberFormatter()
    f.maximumFractionDigits = maxFrac
    f.minimumFractionDigits = 0
    f.usesGroupingSeparator = true
    return f.string(from: NSNumber(value: v)) ?? "\(v)"
}

/// Haptics: a light tap on every log, success for finishing something, heavy for big hits.
enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func hit() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
