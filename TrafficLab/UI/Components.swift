import SwiftUI

// MARK: - 设计令牌

enum Theme {
    static let blue = Color(red: 0.07, green: 0.36, blue: 0.86)
    static let azure = Color(red: 0.09, green: 0.47, blue: 0.95)
    static let teal = Color(red: 0.0, green: 0.72, blue: 0.68)
    static let indigo = Color(red: 0.28, green: 0.24, blue: 0.86)
    static let amber = Color(red: 0.95, green: 0.58, blue: 0.10)
    static let danger = Color(red: 0.86, green: 0.22, blue: 0.24)

    static let heroGradient = LinearGradient(
        colors: [
            Color(red: 0.05, green: 0.27, blue: 0.72),
            Color(red: 0.09, green: 0.50, blue: 0.95),
            Color(red: 0.0, green: 0.72, blue: 0.72)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let accentGradient = LinearGradient(
        colors: [
            Color(red: 0.09, green: 0.45, blue: 0.95),
            Color(red: 0.0, green: 0.72, blue: 0.70)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let warmGradient = LinearGradient(
        colors: [
            Color(red: 0.96, green: 0.62, blue: 0.10),
            Color(red: 0.96, green: 0.42, blue: 0.16)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

// MARK: - 卡片

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: Color.black.opacity(0.05), radius: 12, x: 0, y: 4)
            )
    }
}

extension View {
    func cardStyle(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }
}

// MARK: - 按钮样式

struct GradientButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var gradient: LinearGradient = Theme.accentGradient
    var height: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(gradient)
                    .shadow(color: Theme.azure.opacity(0.28), radius: 10, x: 0, y: 5)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SoftButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var tint: Color = Theme.azure
    var height: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(tint.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(tint.opacity(0.22), lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - 小组件

struct TagView: View {
    let text: String
    var tint: Color = Theme.azure

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.12)))
    }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }
}

struct NoteText: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .semibold))
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(color)
    }
}

struct StepButton: View {
    let icon: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color(.tertiarySystemFill)))
                .foregroundStyle(enabled ? Theme.azure : Color.secondary.opacity(0.35))
        }
        .disabled(!enabled)
        .buttonStyle(.plain)
    }
}

struct ToastBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(
                Capsule().fill(Color.black.opacity(0.82))
            )
            .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 6)
            .padding(.horizontal, 24)
    }
}
