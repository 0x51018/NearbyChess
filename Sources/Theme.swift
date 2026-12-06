import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Dark, warm palette with a green board and green primary actions.
enum Theme {
    static let background = Color(hex: 0x312E2B)
    static let surface = Color(hex: 0x262421)
    static let raised = Color(hex: 0x3C3A37)
    static let raisedShadow = Color(hex: 0x1E1C1A)
    static let text = Color.white
    static let secondaryText = Color(hex: 0xC3C2C0)
    static let mutedText = Color(hex: 0x8B8987)
    static let green = Color(hex: 0x81B64C)
    static let greenShadow = Color(hex: 0x537A33)
    static let red = Color(hex: 0xE0524A)
    static let orange = Color(hex: 0xF0A23B)
    static let lightSquare = Color(hex: 0xEBECD0)
    static let darkSquare = Color(hex: 0x739552)
    static let lightHighlight = Color(hex: 0xF5F682)
    static let darkHighlight = Color(hex: 0xB9CA43)
    static let moveHint = Color.black.opacity(0.17)
}

/// Rounded button with a darker "ledge" underneath that presses down.
struct ChunkyButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind = .primary
    var height: CGFloat = 54

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill = kind == .primary ? Theme.green : Theme.raised
        let ledge = kind == .primary ? Theme.greenShadow : Theme.raisedShadow
        let pressed = configuration.isPressed && isEnabled
        return configuration.label
            .font(.headline)
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(RoundedRectangle(cornerRadius: 12).fill(fill))
            .background(RoundedRectangle(cornerRadius: 12).fill(ledge).offset(y: pressed ? 1 : 4))
            .offset(y: pressed ? 3 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .padding(.bottom, 4)
            .animation(.easeOut(duration: 0.08), value: pressed)
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

struct TopBar: View {
    let title: String
    var icon = "chevron.left"
    let action: () -> Void

    var body: some View {
        ZStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .padding(.horizontal, 56)
            HStack {
                Button(action: action) {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Theme.secondaryText)
                Spacer()
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 4)
    }
}

struct Avatar: View {
    let name: String
    let color: PieceColor
    var size: CGFloat = 38

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.16)
            .fill(color == .white ? Color(hex: 0xE8E6E3) : Color(hex: 0x1C1B19))
            .frame(width: size, height: size)
            .overlay(
                Text(String(name.prefix(1)))
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(color == .white ? Theme.background : Color.white)
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.16).stroke(Color.white.opacity(0.10)))
    }
}

struct ToolbarButton: View {
    let icon: String
    let label: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                Text(label).font(.caption2.weight(.medium))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(disabled ? Theme.mutedText.opacity(0.5) : Theme.secondaryText)
        .disabled(disabled)
    }
}

/// Small floating message shown over the board without changing the layout.
struct Banner: View {
    let text: String
    let icon: String
    var tint: Color = Theme.secondaryText

    var body: some View {
        Label(text, systemImage: icon)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Theme.surface.opacity(0.95)))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }
}
