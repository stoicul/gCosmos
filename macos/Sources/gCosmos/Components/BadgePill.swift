import SwiftUI
import gCosmosCore

struct BadgePill: View {
    let text: String
    var color: Color = Color(hex: "#94A3B8")
    var filled: Bool = false
    var maxWidth: CGFloat? = nil

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .lineLimit(1)
            .truncationMode(.tail)
            .fixedSize(horizontal: maxWidth == nil, vertical: true)
            .frame(maxWidth: maxWidth)
            .foregroundColor(filled ? Color.black.opacity(0.9) : color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(filled ? color : color.opacity(0.14))
            )
            .overlay(
                Capsule()
                    .stroke(color.opacity(filled ? 0 : 0.35), lineWidth: 1)
            )
    }
}

struct SectionHeaderLabel: View {
    let title: String
    let appearance: EffectiveAppearance

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10.5, weight: .bold))
            .tracking(0.8)
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundColor(appearance.textMutedColor)
    }
}

struct CosmosCard<Content: View>: View {
    let appearance: EffectiveAppearance
    var borderColor: Color? = nil
    var padding: CGFloat = 10
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(appearance.panelColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(borderColor ?? appearance.borderSubtleColor, lineWidth: 1)
            )
    }
}
