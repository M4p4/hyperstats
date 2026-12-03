import SwiftUI

enum Theme {
    static let popoverWidth: CGFloat = 900
    static let sidebarWidth: CGFloat = 300
    static let popoverHeight: CGFloat = 690

    static let bg = Color(red: 0.035, green: 0.062, blue: 0.074)
    static let card = Color(red: 0.067, green: 0.102, blue: 0.118)
    static let cardHi = Color(red: 0.094, green: 0.137, blue: 0.157)
    static let stroke = Color.white.opacity(0.07)
    static let accent = Color(red: 0.314, green: 0.824, blue: 0.757)      // mint
    static let up = Color(red: 0.24, green: 0.85, blue: 0.64)
    static let down = Color(red: 0.94, green: 0.39, blue: 0.48)
    static let warn = Color(red: 0.98, green: 0.72, blue: 0.30)
    static let text = Color.white.opacity(0.94)
    static let dim = Color.white.opacity(0.56)
    static let faint = Color.white.opacity(0.34)

    static func pnl(_ v: Double) -> Color { v >= 0 ? up : down }
}

extension View {
    func card(padding: CGFloat = 12) -> some View {
        self.padding(padding)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }

    func numFont(_ size: CGFloat, _ weight: Font.Weight = .medium) -> some View {
        self.font(.system(size: size, weight: weight)).monospacedDigit()
    }
}

struct CoinIcon: View {
    @EnvironmentObject var icons: IconCache
    let coin: String
    var size: CGFloat = 24

    var body: some View {
        let image = icons.icon(for: coin)
        let light = icons.lightBackdrop.contains(coin)
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .padding(light ? size * 0.12 : 0)
            .frame(width: size, height: size)
            .background(light ? Color(white: 0.93) : Color.clear)
            .clipShape(Circle())
    }
}

struct Pill: View {
    let text: String
    var color: Color = Theme.dim
    var filled = false

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.3)
            .foregroundStyle(filled ? Theme.bg : color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(filled ? color : color.opacity(0.14)))
            .fixedSize()
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.faint)
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.faint)
            }
        }
        .padding(.horizontal, 2)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Theme.accent.opacity(0.8))
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 18)
        .card(padding: 0)
    }
}

/// Dark rounded text field used across the app.
struct FieldStyle: ViewModifier {
    var focused = false
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.28)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(focused ? Theme.accent.opacity(0.6) : Theme.stroke, lineWidth: 1))
    }
}

struct AccentButtonStyle: ButtonStyle {
    var enabled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Theme.bg)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
    }
}

struct GhostButtonStyle: ButtonStyle {
    var color: Color = Theme.dim
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.06)))
    }
}
