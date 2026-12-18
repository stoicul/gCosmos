import SwiftUI
import gCosmosCore

struct CosmosButton: View {
    let title: String
    var icon: String? = nil
    let appearance: EffectiveAppearance
    var primary: Bool = false
    var active: Bool = false
    var compact: Bool = false
    var tintColor: Color? = nil
    var disabled: Bool = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        let accent = tintColor ?? appearance.accentColor
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: compact ? 10 : 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: compact ? 11 : 11.5, weight: primary ? .bold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundColor(
                primary
                    ? Color(hex: "#0B0F1A")
                    : active ? accent : appearance.textPrimaryColor
            )
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 4 : 5.5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        primary
                            ? accent
                            : active
                                ? accent.opacity(0.16)
                                : hovering ? appearance.hoverColor : appearance.elevatedColor
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        primary
                            ? Color.clear
                            : active
                                ? accent.opacity(0.7)
                                : hovering ? appearance.borderSubtleColor.opacity(1.8) : appearance.borderSubtleColor,
                        lineWidth: 1
                    )
            )
            .opacity(disabled ? 0.45 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
    }
}

struct CosmosIconButton: View {
    let icon: String
    let appearance: EffectiveAppearance
    var color: Color? = nil
    var primary: Bool = false
    var size: CGFloat = 26
    var bordered: Bool = true
    var disabled: Bool = false
    var helpText: String = ""
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size <= 22 ? 10.5 : 12, weight: .medium))
                .foregroundColor(
                    primary
                        ? Color(hex: "#0B0F1A")
                        : (color ?? (hovering ? appearance.textPrimaryColor : appearance.textSecondaryColor))
                )
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(
                            primary
                                ? appearance.accentColor
                                : hovering
                                    ? appearance.hoverColor
                                    : bordered ? appearance.elevatedColor : Color.clear
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(
                            primary || !bordered ? Color.clear : appearance.borderSubtleColor,
                            lineWidth: 1
                        )
                )
                .opacity(disabled ? 0.45 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
        .onHover { hovering = $0 }
    }
}

struct CosmosTextField: View {
    let placeholder: String
    @Binding var text: String
    let appearance: EffectiveAppearance
    var icon: String? = nil
    var monospaced: Bool = false
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundColor(appearance.textMutedColor)
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(monospaced ? .system(size: 11.5, design: .monospaced) : .system(size: 11.5))
                .foregroundColor(appearance.textPrimaryColor)
                .onSubmit {
                    onSubmit?()
                }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(appearance.obsidianColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(appearance.borderSubtleColor, lineWidth: 1)
        )
    }
}

struct CosmosSegmentedPicker<T: Hashable>: View {
    let options: [(value: T, label: String)]
    @Binding var selection: T
    let appearance: EffectiveAppearance
    var compact: Bool = true

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { opt in
                let isSelected = selection == opt.value
                Button {
                    selection = opt.value
                } label: {
                    Text(opt.label)
                        .font(.system(size: compact ? 11 : 11.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundColor(isSelected ? appearance.accentColor : appearance.textSecondaryColor)
                        .padding(.horizontal, compact ? 8 : 10)
                        .padding(.vertical, compact ? 4 : 5)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(isSelected ? appearance.accentColor.opacity(0.16) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(appearance.obsidianColor))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(appearance.borderSubtleColor, lineWidth: 1))
    }
}
