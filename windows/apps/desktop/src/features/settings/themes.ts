import type React from "react";
import type { AmbientEffect, AppSettings, BackdropEffect } from "../../bridge/types";

export interface AmbientModeSpec {
  id: AmbientEffect;
  label: string;
  shortLabel: string;
  description: string;
  preset?: {
    themeId: string;
    accentColor: string | null;
    backdropEffect: BackdropEffect;
    surfaceOpacity: number;
    translucentChrome: boolean;
    intensity: number;
  };
}

export const AMBIENT_EFFECT_MODES: AmbientModeSpec[] = [
  {
    id: "none",
    label: "None (Standard)",
    shortLabel: "Off",
    description: "Clean workspace without animated ambient effects.",
  },
  {
    id: "snowfall",
    label: "Winter (Snowfall)",
    shortLabel: "Winter",
    description: "Gentle falling snow with interactive bottom snowdrifts that melt during activity.",
    preset: {
      themeId: "winter-frost",
      accentColor: "#7dd3fc",
      backdropEffect: "acrylic",
      surfaceOpacity: 0.86,
      translucentChrome: true,
      intensity: 0.65,
    },
  },
];

export function getAmbientModeSpec(id?: string | null): AmbientModeSpec {
  return AMBIENT_EFFECT_MODES.find((m) => m.id === id) ?? AMBIENT_EFFECT_MODES[0];
}

export interface ThemePreset {
  id: string;
  label: string;
  group: "Cosmos" | "Developer" | "macOS Classic";
  isLight?: boolean;
  isWinter?: boolean;
  swatchBg: string;
  swatchFg: string;
  swatchAccent: string;
  bgObsidianRgb: string;
  bgPanelRgb: string;
  bgElevatedRgb: string;
  bgHoverRgb: string;
  textPrimary: string;
  textSecondary: string;
  textMuted: string;
  accentPrimary: string;
  accentDeep: string;
  accentSecondary: string;
  borderSubtle: string;
  borderStrong: string;
}

export const THEME_PRESETS: ThemePreset[] = [
  // Cosmos
  {
    id: "gcosmos-obsidian",
    label: "gCosmos Obsidian",
    group: "Cosmos",
    swatchBg: "#090d16",
    swatchFg: "#f8fafc",
    swatchAccent: "#fb923c",
    bgObsidianRgb: "9, 13, 22",
    bgPanelRgb: "16, 22, 37",
    bgElevatedRgb: "22, 31, 51",
    bgHoverRgb: "29, 40, 66",
    textPrimary: "#f8fafc",
    textSecondary: "#94a3b8",
    textMuted: "#64748b",
    accentPrimary: "#fb923c",
    accentDeep: "#f97316",
    accentSecondary: "#a855f7",
    borderSubtle: "rgba(148, 163, 184, 0.16)",
    borderStrong: "rgba(251, 146, 60, 0.45)",
  },
  {
    id: "cosmos-dark",
    label: "Cosmos Dark",
    group: "Cosmos",
    swatchBg: "#0b0f17",
    swatchFg: "#e2e8f0",
    swatchAccent: "#38bdf8",
    bgObsidianRgb: "11, 15, 23",
    bgPanelRgb: "17, 24, 39",
    bgElevatedRgb: "26, 36, 56",
    bgHoverRgb: "35, 48, 74",
    textPrimary: "#e2e8f0",
    textSecondary: "#94a3b8",
    textMuted: "#64748b",
    accentPrimary: "#38bdf8",
    accentDeep: "#0284c7",
    accentSecondary: "#818cf8",
    borderSubtle: "rgba(148, 163, 184, 0.18)",
    borderStrong: "rgba(56, 189, 248, 0.45)",
  },
  {
    id: "winter-frost",
    label: "Winter Frost",
    group: "Cosmos",
    isWinter: true,
    swatchBg: "#0a1628",
    swatchFg: "#eff8ff",
    swatchAccent: "#7dd3fc",
    bgObsidianRgb: "10, 22, 40",
    bgPanelRgb: "15, 32, 56",
    bgElevatedRgb: "23, 46, 79",
    bgHoverRgb: "31, 61, 102",
    textPrimary: "#f0f9ff",
    textSecondary: "#bae6fd",
    textMuted: "#7dd3fc",
    accentPrimary: "#7dd3fc",
    accentDeep: "#38bdf8",
    accentSecondary: "#a5f3fc",
    borderSubtle: "rgba(186, 230, 253, 0.22)",
    borderStrong: "rgba(125, 211, 252, 0.55)",
  },

  // Developer
  {
    id: "dracula",
    label: "Dracula",
    group: "Developer",
    swatchBg: "#282a36",
    swatchFg: "#f8f8f2",
    swatchAccent: "#bd93f9",
    bgObsidianRgb: "30, 31, 41",
    bgPanelRgb: "40, 42, 54",
    bgElevatedRgb: "52, 55, 70",
    bgHoverRgb: "68, 71, 90",
    textPrimary: "#f8f8f2",
    textSecondary: "#cbd5e1",
    textMuted: "#8be9fd",
    accentPrimary: "#bd93f9",
    accentDeep: "#9d6ef5",
    accentSecondary: "#ff79c6",
    borderSubtle: "rgba(189, 147, 249, 0.2)",
    borderStrong: "rgba(189, 147, 249, 0.5)",
  },
  {
    id: "tokyo-night",
    label: "Tokyo Night",
    group: "Developer",
    swatchBg: "#1a1b26",
    swatchFg: "#c0caf5",
    swatchAccent: "#7aa2f7",
    bgObsidianRgb: "22, 22, 30",
    bgPanelRgb: "26, 27, 38",
    bgElevatedRgb: "36, 40, 59",
    bgHoverRgb: "47, 53, 77",
    textPrimary: "#c0caf5",
    textSecondary: "#a9b1d6",
    textMuted: "#737aa2",
    accentPrimary: "#7aa2f7",
    accentDeep: "#5a85e6",
    accentSecondary: "#bb9af7",
    borderSubtle: "rgba(122, 162, 247, 0.18)",
    borderStrong: "rgba(122, 162, 247, 0.48)",
  },
  {
    id: "midnight-slate",
    label: "Nord Slate",
    group: "Developer",
    swatchBg: "#0f141c",
    swatchFg: "#d8dee9",
    swatchAccent: "#88c0d0",
    bgObsidianRgb: "15, 20, 28",
    bgPanelRgb: "24, 31, 42",
    bgElevatedRgb: "35, 44, 59",
    bgHoverRgb: "46, 58, 77",
    textPrimary: "#eceff4",
    textSecondary: "#d8dee9",
    textMuted: "#81a1c1",
    accentPrimary: "#88c0d0",
    accentDeep: "#5e81ac",
    accentSecondary: "#a3be8c",
    borderSubtle: "rgba(136, 192, 208, 0.18)",
    borderStrong: "rgba(136, 192, 208, 0.48)",
  },
  {
    id: "solarized-dark",
    label: "Solarized Dark",
    group: "Developer",
    swatchBg: "#002b36",
    swatchFg: "#93a1a1",
    swatchAccent: "#2aa198",
    bgObsidianRgb: "0, 35, 44",
    bgPanelRgb: "0, 43, 54",
    bgElevatedRgb: "7, 54, 66",
    bgHoverRgb: "13, 71, 86",
    textPrimary: "#eee8d5",
    textSecondary: "#93a1a1",
    textMuted: "#657b83",
    accentPrimary: "#2aa198",
    accentDeep: "#1e8079",
    accentSecondary: "#268bd2",
    borderSubtle: "rgba(147, 161, 161, 0.2)",
    borderStrong: "rgba(42, 161, 152, 0.5)",
  },
  {
    id: "gruvbox-dark",
    label: "Gruvbox Dark",
    group: "Developer",
    swatchBg: "#282828",
    swatchFg: "#ebdbb2",
    swatchAccent: "#fabd2f",
    bgObsidianRgb: "29, 32, 33",
    bgPanelRgb: "40, 40, 40",
    bgElevatedRgb: "50, 48, 47",
    bgHoverRgb: "69, 64, 61",
    textPrimary: "#ebdbb2",
    textSecondary: "#d5c4a1",
    textMuted: "#a89984",
    accentPrimary: "#fabd2f",
    accentDeep: "#d79921",
    accentSecondary: "#fe8019",
    borderSubtle: "rgba(235, 219, 178, 0.16)",
    borderStrong: "rgba(250, 189, 47, 0.48)",
  },

  // macOS Classic
  {
    id: "pro-dark",
    label: "Pro (macOS)",
    group: "macOS Classic",
    swatchBg: "#000000",
    swatchFg: "#f2f2f2",
    swatchAccent: "#a3a3a3",
    bgObsidianRgb: "0, 0, 0",
    bgPanelRgb: "16, 16, 18",
    bgElevatedRgb: "28, 28, 32",
    bgHoverRgb: "44, 44, 50",
    textPrimary: "#f2f2f2",
    textSecondary: "#b3b3b3",
    textMuted: "#737373",
    accentPrimary: "#e5e5e5",
    accentDeep: "#a3a3a3",
    accentSecondary: "#60a5fa",
    borderSubtle: "rgba(255, 255, 255, 0.14)",
    borderStrong: "rgba(255, 255, 255, 0.4)",
  },
  {
    id: "homebrew",
    label: "Homebrew (macOS)",
    group: "macOS Classic",
    swatchBg: "#000000",
    swatchFg: "#00ff00",
    swatchAccent: "#00d900",
    bgObsidianRgb: "0, 10, 2",
    bgPanelRgb: "4, 18, 8",
    bgElevatedRgb: "10, 29, 14",
    bgHoverRgb: "18, 45, 23",
    textPrimary: "#86efac",
    textSecondary: "#4ade80",
    textMuted: "#22c55e",
    accentPrimary: "#22c55e",
    accentDeep: "#16a34a",
    accentSecondary: "#00e5e5",
    borderSubtle: "rgba(34, 197, 94, 0.22)",
    borderStrong: "rgba(34, 197, 94, 0.5)",
  },
  {
    id: "ocean",
    label: "Ocean (macOS)",
    group: "macOS Classic",
    swatchBg: "#224fbc",
    swatchFg: "#ffffff",
    swatchAccent: "#60a5fa",
    bgObsidianRgb: "18, 43, 107",
    bgPanelRgb: "26, 59, 140",
    bgElevatedRgb: "34, 79, 188",
    bgHoverRgb: "46, 98, 214",
    textPrimary: "#ffffff",
    textSecondary: "#dbeafe",
    textMuted: "#93c5fd",
    accentPrimary: "#60a5fa",
    accentDeep: "#3b82f6",
    accentSecondary: "#38bdf8",
    borderSubtle: "rgba(219, 234, 254, 0.22)",
    borderStrong: "rgba(147, 197, 253, 0.55)",
  },
  {
    id: "grass",
    label: "Grass (macOS)",
    group: "macOS Classic",
    swatchBg: "#13773d",
    swatchFg: "#fff0a5",
    swatchAccent: "#86efac",
    bgObsidianRgb: "13, 82, 42",
    bgPanelRgb: "19, 105, 55",
    bgElevatedRgb: "25, 128, 68",
    bgHoverRgb: "33, 148, 82",
    textPrimary: "#fffbeb",
    textSecondary: "#fef08a",
    textMuted: "#bbf7d0",
    accentPrimary: "#86efac",
    accentDeep: "#4ade80",
    accentSecondary: "#fde047",
    borderSubtle: "rgba(187, 247, 208, 0.24)",
    borderStrong: "rgba(134, 239, 172, 0.55)",
  },
  {
    id: "red-sands",
    label: "Red Sands (macOS)",
    group: "macOS Classic",
    swatchBg: "#7a251e",
    swatchFg: "#d7c9a7",
    swatchAccent: "#f97316",
    bgObsidianRgb: "84, 25, 20",
    bgPanelRgb: "107, 32, 26",
    bgElevatedRgb: "128, 41, 34",
    bgHoverRgb: "150, 52, 44",
    textPrimary: "#fef3c7",
    textSecondary: "#e7d8b1",
    textMuted: "#fca5a5",
    accentPrimary: "#fb923c",
    accentDeep: "#f97316",
    accentSecondary: "#fbbf24",
    borderSubtle: "rgba(254, 243, 199, 0.2)",
    borderStrong: "rgba(251, 146, 60, 0.55)",
  },
  {
    id: "novel",
    label: "Novel (macOS)",
    group: "macOS Classic",
    isLight: true,
    swatchBg: "#dfdbc3",
    swatchFg: "#3b2322",
    swatchAccent: "#92400e",
    bgObsidianRgb: "235, 231, 210",
    bgPanelRgb: "223, 219, 195",
    bgElevatedRgb: "212, 207, 180",
    bgHoverRgb: "199, 193, 165",
    textPrimary: "#2b1918",
    textSecondary: "#573d3a",
    textMuted: "#7a5e5a",
    accentPrimary: "#b45309",
    accentDeep: "#92400e",
    accentSecondary: "#7c3aed",
    borderSubtle: "rgba(59, 35, 34, 0.16)",
    borderStrong: "rgba(180, 83, 9, 0.48)",
  },
  {
    id: "basic-light",
    label: "Basic Light (macOS)",
    group: "macOS Classic",
    isLight: true,
    swatchBg: "#ffffff",
    swatchFg: "#0f172a",
    swatchAccent: "#0284c7",
    bgObsidianRgb: "248, 250, 252",
    bgPanelRgb: "255, 255, 255",
    bgElevatedRgb: "241, 245, 249",
    bgHoverRgb: "226, 232, 240",
    textPrimary: "#0f172a",
    textSecondary: "#334155",
    textMuted: "#64748b",
    accentPrimary: "#0284c7",
    accentDeep: "#0369a1",
    accentSecondary: "#7c3aed",
    borderSubtle: "rgba(15, 23, 42, 0.14)",
    borderStrong: "rgba(2, 132, 199, 0.45)",
  },
];

export const THEME_MAP: Record<string, ThemePreset> = Object.fromEntries(
  THEME_PRESETS.map((t) => [t.id, t])
);

export const ACCENT_SWATCHES: { id: string; label: string; color: string; deep: string }[] = [
  { id: "coral", label: "Cosmos Coral", color: "#fb923c", deep: "#f97316" },
  { id: "sky", label: "Sky", color: "#38bdf8", deep: "#0284c7" },
  { id: "emerald", label: "Emerald", color: "#34d399", deep: "#059669" },
  { id: "violet", label: "Violet", color: "#a855f7", deep: "#7e22ce" },
  { id: "ice", label: "Winter Ice", color: "#7dd3fc", deep: "#0ea5e9" },
  { id: "amber", label: "Amber", color: "#fbbf24", deep: "#d97706" },
  { id: "rose", label: "Rose", color: "#f43f5e", deep: "#e11d48" },
  { id: "pink", label: "Pink", color: "#ec4899", deep: "#db2777" },
];

export function normalizeProjectKey(path: string): string {
  return path.trim().replace(/\\/g, "/").replace(/\/+$/, "").toLowerCase();
}

export function getThemePreset(themeId?: string | null): ThemePreset {
  if (themeId && THEME_MAP[themeId]) {
    return THEME_MAP[themeId];
  }
  return THEME_MAP["gcosmos-obsidian"];
}

export interface EffectiveAppearance {
  theme: ThemePreset;
  accentPrimary: string;
  accentDeep: string;
  surfaceOpacity: number;
  ambientEffect: AmbientEffect;
  ambientEffectIntensity: number;
  isWinter: boolean;
  hasProjectOverride: boolean;
}

export function resolveEffectiveAppearance(
  settings: AppSettings,
  projectRoot?: string | null,
  activeWorktreePath?: string | null
): EffectiveAppearance {
  const worktreeOverride = activeWorktreePath
    ? settings.projectAppearances[normalizeProjectKey(activeWorktreePath)]
    : undefined;
  const projectOverride = projectRoot
    ? settings.projectAppearances[normalizeProjectKey(projectRoot)]
    : undefined;

  const override = worktreeOverride ?? projectOverride;
  const hasProjectOverride = Boolean(
    override &&
      (override.themeId ||
        override.accentColor ||
        override.surfaceOpacity != null ||
        override.ambientEffect)
  );

  const theme = getThemePreset(override?.themeId ?? settings.theme);
  const chosenAccent = override?.accentColor ?? settings.accentColor ?? theme.accentPrimary;
  const matchingSwatch = ACCENT_SWATCHES.find(
    (s) => s.color.toLowerCase() === chosenAccent.toLowerCase()
  );
  const accentDeep = matchingSwatch ? matchingSwatch.deep : theme.accentDeep;

  const rawOpacity = override?.surfaceOpacity ?? settings.surfaceOpacity ?? 1;
  const surfaceOpacity = Math.max(0.35, Math.min(1.0, rawOpacity));
  const ambientEffect = (override?.ambientEffect ?? settings.ambientEffect ?? "none") as AmbientEffect;
  const ambientEffectIntensity = Math.max(
    0.15,
    Math.min(1.0, override?.ambientEffectIntensity ?? settings.ambientEffectIntensity ?? 0.55)
  );

  return {
    theme,
    accentPrimary: chosenAccent,
    accentDeep,
    surfaceOpacity,
    ambientEffect,
    ambientEffectIntensity,
    isWinter: Boolean(theme.isWinter || ambientEffect === "snowfall"),
    hasProjectOverride,
  };
}

function hexToRgba(hex: string, alpha: number): string | null {
  const cleaned = hex.replace("#", "");
  if (cleaned.length !== 6) return null;
  const r = parseInt(cleaned.slice(0, 2), 16);
  const g = parseInt(cleaned.slice(2, 4), 16);
  const b = parseInt(cleaned.slice(4, 6), 16);
  if (Number.isNaN(r) || Number.isNaN(g) || Number.isNaN(b)) return null;
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

export function buildThemeCssVars(
  resolved: EffectiveAppearance,
  translucentChrome: boolean
): React.CSSProperties {
  const { theme, accentPrimary, accentDeep, surfaceOpacity } = resolved;
  const borderStrong = hexToRgba(accentPrimary, 0.48) ?? theme.borderStrong;
  const chromeAlpha = translucentChrome ? Math.max(0.3, Math.min(0.9, surfaceOpacity)) : 0.94;

  return {
    "--bg-obsidian-rgb": theme.bgObsidianRgb,
    "--bg-panel-rgb": theme.bgPanelRgb,
    "--bg-elevated-rgb": theme.bgElevatedRgb,
    "--bg-hover-rgb": theme.bgHoverRgb,
    "--bg-obsidian": `rgb(${theme.bgObsidianRgb})`,
    "--bg-panel": `rgb(${theme.bgPanelRgb})`,
    "--bg-elevated": `rgb(${theme.bgElevatedRgb})`,
    "--bg-hover": `rgb(${theme.bgHoverRgb})`,
    "--text-primary": theme.textPrimary,
    "--text-secondary": theme.textSecondary,
    "--text-muted": theme.textMuted,
    "--accent-coral": accentPrimary,
    "--accent-coral-deep": accentDeep,
    "--accent-violet": theme.accentSecondary,
    "--border-subtle": theme.borderSubtle,
    "--border-strong": borderStrong,
    "--surface-alpha": surfaceOpacity.toFixed(2),
    "--chrome-alpha": chromeAlpha.toFixed(2),
  } as React.CSSProperties;
}
