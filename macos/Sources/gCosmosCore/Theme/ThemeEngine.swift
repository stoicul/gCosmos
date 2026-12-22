import Foundation
import SwiftUI

public struct RGBColor: Hashable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(_ r: Int, _ g: Int, _ b: Int) {
        self.r = Double(r) / 255.0
        self.g = Double(g) / 255.0
        self.b = Double(b) / 255.0
    }

    public func color(alpha: Double = 1.0) -> Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

public extension Color {
    init(hex: String, alpha: Double = 1.0) {
        let bytes = Array(hex.utf8)
        var start = 0
        var end = bytes.count
        while start < end && (bytes[start] == 0x20 || bytes[start] == 0x09 || bytes[start] == 0x23) {
            start += 1
        }
        while end > start && (bytes[end - 1] == 0x20 || bytes[end - 1] == 0x09) {
            end -= 1
        }
        if end - start == 6 {
            @inline(__always)
            func nibble(_ b: UInt8) -> UInt64? {
                switch b {
                case 0x30...0x39: return UInt64(b - 0x30)
                case 0x41...0x46: return UInt64(b - 0x41 + 10)
                case 0x61...0x66: return UInt64(b - 0x61 + 10)
                default: return nil
                }
            }
            if let n0 = nibble(bytes[start]),
               let n1 = nibble(bytes[start + 1]),
               let n2 = nibble(bytes[start + 2]),
               let n3 = nibble(bytes[start + 3]),
               let n4 = nibble(bytes[start + 4]),
               let n5 = nibble(bytes[start + 5])
            {
                let r = Double((n0 << 4) | n1) / 255.0
                let g = Double((n2 << 4) | n3) / 255.0
                let b = Double((n4 << 4) | n5) / 255.0
                self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
                return
            }
        }
        self.init(.sRGB, red: 0.984, green: 0.573, blue: 0.235, opacity: alpha)
    }
}

public enum ThemeGroup: String, CaseIterable, Sendable {
    case cosmos = "Cosmos"
    case developer = "Developer"
    case macosClassic = "macOS Classic"
}

public struct ThemePreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let group: ThemeGroup
    public let isLight: Bool
    public let isWinter: Bool
    public let swatchBg: String
    public let swatchFg: String
    public let swatchAccent: String
    public let bgObsidian: RGBColor
    public let bgPanel: RGBColor
    public let bgElevated: RGBColor
    public let bgHover: RGBColor
    public let textPrimary: String
    public let textSecondary: String
    public let textMuted: String
    public let accentPrimary: String
    public let accentDeep: String
    public let accentSecondary: String
    public let borderSubtleOpacity: Double
    public let borderBaseHex: String
}

public struct AccentSwatch: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let color: String
    public let deep: String
}

public struct AmbientPresetValues: Sendable {
    public let themeId: String
    public let accentColor: String?
    public let backdropEffect: BackdropEffect
    public let surfaceOpacity: Double
    public let translucentChrome: Bool
    public let intensity: Double
}

public struct AmbientModeSpec: Identifiable, Sendable {
    public let id: AmbientEffect
    public let label: String
    public let shortLabel: String
    public let description: String
    public let preset: AmbientPresetValues?
}

public struct EffectiveAppearance: Sendable {
    public let theme: ThemePreset
    public let accentPrimary: String
    public let accentDeep: String
    public let surfaceOpacity: Double
    public let backdropEffect: BackdropEffect
    public let ambientEffect: AmbientEffect
    public let ambientEffectIntensity: Double
    public let isWinter: Bool
    public let hasProjectOverride: Bool
    public let translucentChrome: Bool

    public let obsidianColor: Color
    public let panelColor: Color
    public let elevatedColor: Color
    public let hoverColor: Color
    public let chromeColor: Color
    public let textPrimaryColor: Color
    public let textSecondaryColor: Color
    public let textMutedColor: Color
    public let accentColor: Color
    public let accentDeepColor: Color
    public let secondaryAccentColor: Color
    public let borderSubtleColor: Color
    public let borderStrongColor: Color

    public init(
        theme: ThemePreset,
        accentPrimary: String,
        accentDeep: String,
        surfaceOpacity: Double,
        backdropEffect: BackdropEffect,
        ambientEffect: AmbientEffect,
        ambientEffectIntensity: Double,
        isWinter: Bool,
        hasProjectOverride: Bool,
        translucentChrome: Bool
    ) {
        self.theme = theme
        self.accentPrimary = accentPrimary
        self.accentDeep = accentDeep
        self.surfaceOpacity = surfaceOpacity
        self.backdropEffect = backdropEffect
        self.ambientEffect = ambientEffect
        self.ambientEffectIntensity = ambientEffectIntensity
        self.isWinter = isWinter
        self.hasProjectOverride = hasProjectOverride
        self.translucentChrome = translucentChrome

        let paintAlpha = backdropEffect != .none
            ? max(0.08, min(0.85, surfaceOpacity * 0.58))
            : surfaceOpacity
        self.obsidianColor = theme.bgObsidian.color(alpha: paintAlpha)
        self.panelColor = theme.bgPanel.color(alpha: min(1.0, paintAlpha + (backdropEffect != .none ? 0.06 : 0.0)))
        self.elevatedColor = theme.bgElevated.color(alpha: min(1.0, paintAlpha + 0.10))
        self.hoverColor = theme.bgHover.color(alpha: min(1.0, paintAlpha + 0.14))

        if translucentChrome {
            let alpha = backdropEffect != .none
                ? max(0.08, min(0.75, surfaceOpacity * 0.48))
                : max(0.20, min(0.92, surfaceOpacity))
            self.chromeColor = theme.bgPanel.color(alpha: alpha)
        } else {
            let solidAlpha = backdropEffect != .none ? 0.82 : max(0.88, surfaceOpacity)
            self.chromeColor = theme.bgPanel.color(alpha: solidAlpha)
        }

        self.textPrimaryColor = Color(hex: theme.textPrimary)
        self.textSecondaryColor = Color(hex: theme.textSecondary)
        self.textMutedColor = Color(hex: theme.textMuted)
        self.accentColor = Color(hex: accentPrimary)
        self.accentDeepColor = Color(hex: accentDeep)
        self.secondaryAccentColor = Color(hex: theme.accentSecondary)
        self.borderSubtleColor = Color(hex: theme.borderBaseHex, alpha: theme.borderSubtleOpacity)
        self.borderStrongColor = Color(hex: accentPrimary, alpha: 0.48)
    }
}

public enum ThemeCatalog {
    public static let ambientModes: [AmbientModeSpec] = [
        AmbientModeSpec(
            id: .none,
            label: "None (Standard)",
            shortLabel: "Off",
            description: "Clean workspace without animated ambient effects.",
            preset: nil
        ),
        AmbientModeSpec(
            id: .snowfall,
            label: "Winter (Snowfall)",
            shortLabel: "Winter",
            description: "Gentle falling snow with interactive bottom snowdrifts that melt during activity.",
            preset: AmbientPresetValues(
                themeId: "winter-frost",
                accentColor: "#7dd3fc",
                backdropEffect: .acrylic,
                surfaceOpacity: 0.86,
                translucentChrome: true,
                intensity: 0.65
            )
        ),
    ]

    public static let presets: [ThemePreset] = [
        // Cosmos
        ThemePreset(
            id: "gcosmos-obsidian", label: "gCosmos Obsidian", group: .cosmos, isLight: false, isWinter: false,
            swatchBg: "#090d16", swatchFg: "#f8fafc", swatchAccent: "#fb923c",
            bgObsidian: RGBColor(9, 13, 22), bgPanel: RGBColor(16, 22, 37), bgElevated: RGBColor(22, 31, 51), bgHover: RGBColor(29, 40, 66),
            textPrimary: "#f8fafc", textSecondary: "#94a3b8", textMuted: "#64748b",
            accentPrimary: "#fb923c", accentDeep: "#f97316", accentSecondary: "#a855f7",
            borderSubtleOpacity: 0.16, borderBaseHex: "#94a3b8"
        ),
        ThemePreset(
            id: "cosmos-dark", label: "Cosmos Dark", group: .cosmos, isLight: false, isWinter: false,
            swatchBg: "#0b0f17", swatchFg: "#e2e8f0", swatchAccent: "#38bdf8",
            bgObsidian: RGBColor(11, 15, 23), bgPanel: RGBColor(17, 24, 39), bgElevated: RGBColor(26, 36, 56), bgHover: RGBColor(35, 48, 74),
            textPrimary: "#e2e8f0", textSecondary: "#94a3b8", textMuted: "#64748b",
            accentPrimary: "#38bdf8", accentDeep: "#0284c7", accentSecondary: "#818cf8",
            borderSubtleOpacity: 0.18, borderBaseHex: "#94a3b8"
        ),
        ThemePreset(
            id: "winter-frost", label: "Winter Frost", group: .cosmos, isLight: false, isWinter: true,
            swatchBg: "#0a1628", swatchFg: "#eff8ff", swatchAccent: "#7dd3fc",
            bgObsidian: RGBColor(10, 22, 40), bgPanel: RGBColor(15, 32, 56), bgElevated: RGBColor(23, 46, 79), bgHover: RGBColor(31, 61, 102),
            textPrimary: "#f0f9ff", textSecondary: "#bae6fd", textMuted: "#7dd3fc",
            accentPrimary: "#7dd3fc", accentDeep: "#38bdf8", accentSecondary: "#a5f3fc",
            borderSubtleOpacity: 0.22, borderBaseHex: "#bae6fd"
        ),
        // Developer
        ThemePreset(
            id: "dracula", label: "Dracula", group: .developer, isLight: false, isWinter: false,
            swatchBg: "#282a36", swatchFg: "#f8f8f2", swatchAccent: "#bd93f9",
            bgObsidian: RGBColor(30, 31, 41), bgPanel: RGBColor(40, 42, 54), bgElevated: RGBColor(52, 55, 70), bgHover: RGBColor(68, 71, 90),
            textPrimary: "#f8f8f2", textSecondary: "#cbd5e1", textMuted: "#8be9fd",
            accentPrimary: "#bd93f9", accentDeep: "#9d6ef5", accentSecondary: "#ff79c6",
            borderSubtleOpacity: 0.20, borderBaseHex: "#bd93f9"
        ),
        ThemePreset(
            id: "tokyo-night", label: "Tokyo Night", group: .developer, isLight: false, isWinter: false,
            swatchBg: "#1a1b26", swatchFg: "#c0caf5", swatchAccent: "#7aa2f7",
            bgObsidian: RGBColor(22, 22, 30), bgPanel: RGBColor(26, 27, 38), bgElevated: RGBColor(36, 40, 59), bgHover: RGBColor(47, 53, 77),
            textPrimary: "#c0caf5", textSecondary: "#a9b1d6", textMuted: "#737aa2",
            accentPrimary: "#7aa2f7", accentDeep: "#5a85e6", accentSecondary: "#bb9af7",
            borderSubtleOpacity: 0.18, borderBaseHex: "#7aa2f7"
        ),
        ThemePreset(
            id: "midnight-slate", label: "Nord Slate", group: .developer, isLight: false, isWinter: false,
            swatchBg: "#0f141c", swatchFg: "#d8dee9", swatchAccent: "#88c0d0",
            bgObsidian: RGBColor(15, 20, 28), bgPanel: RGBColor(24, 31, 42), bgElevated: RGBColor(35, 44, 59), bgHover: RGBColor(46, 58, 77),
            textPrimary: "#eceff4", textSecondary: "#d8dee9", textMuted: "#81a1c1",
            accentPrimary: "#88c0d0", accentDeep: "#5e81ac", accentSecondary: "#a3be8c",
            borderSubtleOpacity: 0.18, borderBaseHex: "#88c0d0"
        ),
        ThemePreset(
            id: "solarized-dark", label: "Solarized Dark", group: .developer, isLight: false, isWinter: false,
            swatchBg: "#002b36", swatchFg: "#93a1a1", swatchAccent: "#2aa198",
            bgObsidian: RGBColor(0, 35, 44), bgPanel: RGBColor(0, 43, 54), bgElevated: RGBColor(7, 54, 66), bgHover: RGBColor(13, 71, 86),
            textPrimary: "#eee8d5", textSecondary: "#93a1a1", textMuted: "#657b83",
            accentPrimary: "#2aa198", accentDeep: "#1e8079", accentSecondary: "#268bd2",
            borderSubtleOpacity: 0.20, borderBaseHex: "#93a1a1"
        ),
        ThemePreset(
            id: "gruvbox-dark", label: "Gruvbox Dark", group: .developer, isLight: false, isWinter: false,
            swatchBg: "#282828", swatchFg: "#ebdbb2", swatchAccent: "#fabd2f",
            bgObsidian: RGBColor(29, 32, 33), bgPanel: RGBColor(40, 40, 40), bgElevated: RGBColor(50, 48, 47), bgHover: RGBColor(69, 64, 61),
            textPrimary: "#ebdbb2", textSecondary: "#d5c4a1", textMuted: "#a89984",
            accentPrimary: "#fabd2f", accentDeep: "#d79921", accentSecondary: "#fe8019",
            borderSubtleOpacity: 0.16, borderBaseHex: "#ebdbb2"
        ),
        // macOS Classic
        ThemePreset(
            id: "pro-dark", label: "Pro (macOS)", group: .macosClassic, isLight: false, isWinter: false,
            swatchBg: "#000000", swatchFg: "#f2f2f2", swatchAccent: "#a3a3a3",
            bgObsidian: RGBColor(0, 0, 0), bgPanel: RGBColor(16, 16, 18), bgElevated: RGBColor(28, 28, 32), bgHover: RGBColor(44, 44, 50),
            textPrimary: "#f2f2f2", textSecondary: "#b3b3b3", textMuted: "#737373",
            accentPrimary: "#e5e5e5", accentDeep: "#a3a3a3", accentSecondary: "#60a5fa",
            borderSubtleOpacity: 0.14, borderBaseHex: "#ffffff"
        ),
        ThemePreset(
            id: "homebrew", label: "Homebrew (macOS)", group: .macosClassic, isLight: false, isWinter: false,
            swatchBg: "#000000", swatchFg: "#00ff00", swatchAccent: "#00d900",
            bgObsidian: RGBColor(0, 10, 2), bgPanel: RGBColor(4, 18, 8), bgElevated: RGBColor(10, 29, 14), bgHover: RGBColor(18, 45, 23),
            textPrimary: "#86efac", textSecondary: "#4ade80", textMuted: "#22c55e",
            accentPrimary: "#22c55e", accentDeep: "#16a34a", accentSecondary: "#00e5e5",
            borderSubtleOpacity: 0.22, borderBaseHex: "#22c55e"
        ),
        ThemePreset(
            id: "ocean", label: "Ocean (macOS)", group: .macosClassic, isLight: false, isWinter: false,
            swatchBg: "#224fbc", swatchFg: "#ffffff", swatchAccent: "#60a5fa",
            bgObsidian: RGBColor(18, 43, 107), bgPanel: RGBColor(26, 59, 140), bgElevated: RGBColor(34, 79, 188), bgHover: RGBColor(46, 98, 214),
            textPrimary: "#ffffff", textSecondary: "#dbeafe", textMuted: "#93c5fd",
            accentPrimary: "#60a5fa", accentDeep: "#3b82f6", accentSecondary: "#38bdf8",
            borderSubtleOpacity: 0.22, borderBaseHex: "#dbeafe"
        ),
        ThemePreset(
            id: "grass", label: "Grass (macOS)", group: .macosClassic, isLight: false, isWinter: false,
            swatchBg: "#13773d", swatchFg: "#fff0a5", swatchAccent: "#86efac",
            bgObsidian: RGBColor(13, 82, 42), bgPanel: RGBColor(19, 105, 55), bgElevated: RGBColor(25, 128, 68), bgHover: RGBColor(33, 148, 82),
            textPrimary: "#fffbeb", textSecondary: "#fef08a", textMuted: "#bbf7d0",
            accentPrimary: "#86efac", accentDeep: "#4ade80", accentSecondary: "#fde047",
            borderSubtleOpacity: 0.24, borderBaseHex: "#bbf7d0"
        ),
        ThemePreset(
            id: "red-sands", label: "Red Sands (macOS)", group: .macosClassic, isLight: false, isWinter: false,
            swatchBg: "#7a251e", swatchFg: "#d7c9a7", swatchAccent: "#f97316",
            bgObsidian: RGBColor(84, 25, 20), bgPanel: RGBColor(107, 32, 26), bgElevated: RGBColor(128, 41, 34), bgHover: RGBColor(150, 52, 44),
            textPrimary: "#fef3c7", textSecondary: "#e7d8b1", textMuted: "#fca5a5",
            accentPrimary: "#fb923c", accentDeep: "#f97316", accentSecondary: "#fbbf24",
            borderSubtleOpacity: 0.20, borderBaseHex: "#fef3c7"
        ),
        ThemePreset(
            id: "novel", label: "Novel (macOS)", group: .macosClassic, isLight: true, isWinter: false,
            swatchBg: "#dfdbc3", swatchFg: "#3b2322", swatchAccent: "#92400e",
            bgObsidian: RGBColor(235, 231, 210), bgPanel: RGBColor(223, 219, 195), bgElevated: RGBColor(212, 207, 180), bgHover: RGBColor(199, 193, 165),
            textPrimary: "#2b1918", textSecondary: "#573d3a", textMuted: "#7a5e5a",
            accentPrimary: "#b45309", accentDeep: "#92400e", accentSecondary: "#7c3aed",
            borderSubtleOpacity: 0.16, borderBaseHex: "#3b2322"
        ),
        ThemePreset(
            id: "basic-light", label: "Basic Light (macOS)", group: .macosClassic, isLight: true, isWinter: false,
            swatchBg: "#ffffff", swatchFg: "#0f172a", swatchAccent: "#0284c7",
            bgObsidian: RGBColor(248, 250, 252), bgPanel: RGBColor(255, 255, 255), bgElevated: RGBColor(241, 245, 249), bgHover: RGBColor(226, 232, 240),
            textPrimary: "#0f172a", textSecondary: "#334155", textMuted: "#64748b",
            accentPrimary: "#0284c7", accentDeep: "#0369a1", accentSecondary: "#7c3aed",
            borderSubtleOpacity: 0.14, borderBaseHex: "#0f172a"
        ),
    ]

    public static let accentSwatches: [AccentSwatch] = [
        AccentSwatch(id: "coral", label: "Cosmos Coral", color: "#fb923c", deep: "#f97316"),
        AccentSwatch(id: "sky", label: "Sky", color: "#38bdf8", deep: "#0284c7"),
        AccentSwatch(id: "emerald", label: "Emerald", color: "#34d399", deep: "#059669"),
        AccentSwatch(id: "violet", label: "Violet", color: "#a855f7", deep: "#7e22ce"),
        AccentSwatch(id: "ice", label: "Winter Ice", color: "#7dd3fc", deep: "#0ea5e9"),
        AccentSwatch(id: "amber", label: "Amber", color: "#fbbf24", deep: "#d97706"),
        AccentSwatch(id: "rose", label: "Rose", color: "#f43f5e", deep: "#e11d48"),
        AccentSwatch(id: "pink", label: "Pink", color: "#ec4899", deep: "#db2777"),
    ]

    public static let lanePaletteHex: [String] = [
        "#FB923C", // Solar Coral
        "#A855F7", // Cosmic Violet
        "#38BDF8", // Sky Cyan
        "#34D399", // Emerald Teal
        "#FBBF24", // Amber Gold
        "#F472B6", // Rose Pink
    ]

    public static func normalizeProjectKey(_ path: String) -> String {
        var s = path.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        while s.count > 1 && s.hasSuffix("/") {
            s.removeLast()
        }
        return s.lowercased()
    }

    public static func preset(for id: String?) -> ThemePreset {
        if let id, let found = presets.first(where: { $0.id == id }) {
            return found
        }
        return presets[0]
    }

    public static func ambientSpec(for id: AmbientEffect?) -> AmbientModeSpec {
        ambientModes.first(where: { $0.id == id }) ?? ambientModes[0]
    }

    public static func resolveEffectiveAppearance(
        settings: AppSettings,
        projectRoot: String? = nil,
        activeWorktreePath: String? = nil
    ) -> EffectiveAppearance {
        let wtOverride = activeWorktreePath.flatMap { settings.projectAppearances[normalizeProjectKey($0)] }
        let projOverride = projectRoot.flatMap { settings.projectAppearances[normalizeProjectKey($0)] }
        let override = wtOverride ?? projOverride

        let hasOverride = override.map {
            $0.themeId != nil || $0.accentColor != nil || $0.surfaceOpacity != nil || $0.ambientEffect != nil
        } ?? false

        let theme = preset(for: override?.themeId ?? settings.theme)
        let chosenAccent = override?.accentColor ?? settings.accentColor ?? theme.accentPrimary
        let deep = accentSwatches.first(where: { $0.color.caseInsensitiveCompare(chosenAccent) == .orderedSame })?.deep ?? theme.accentDeep
        let opacity = max(0.20, min(1.0, override?.surfaceOpacity ?? settings.surfaceOpacity))
        let ambient = override?.ambientEffect ?? settings.ambientEffect
        let intensity = max(0.15, min(1.0, override?.ambientEffectIntensity ?? settings.ambientEffectIntensity))

        return EffectiveAppearance(
            theme: theme,
            accentPrimary: chosenAccent,
            accentDeep: deep,
            surfaceOpacity: opacity,
            backdropEffect: settings.backdropEffect,
            ambientEffect: ambient,
            ambientEffectIntensity: intensity,
            isWinter: theme.isWinter || ambient == .snowfall,
            hasProjectOverride: hasOverride,
            translucentChrome: settings.translucentChrome
        )
    }
}
