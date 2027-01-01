import React, { useEffect, useState } from "react";
import {
  ArrowDownCircle,
  FolderGit2,
  FolderPlus,
  FolderTree,
  GitBranch,
  Palette,
  RefreshCw,
  RotateCcw,
  Save,
  Settings,
  Sparkles,
  Trash2,
  X,
} from "lucide-react";
import { Modal } from "../../components/Modal";
import type {
  AmbientEffect,
  AppSettings,
  BackdropEffect,
  GitConfigSettings,
} from "../../bridge/types";
import {
  pickFolderDialog,
  readGitConfig,
  saveAppSettings,
  writeGitConfig,
} from "../../bridge/gcosmosBridge";
import { useAppStore, type SettingsTab } from "../../stores/appStore";
import {
  ACCENT_SWATCHES,
  AMBIENT_EFFECT_MODES,
  THEME_PRESETS,
  getAmbientModeSpec,
  normalizeProjectKey,
  resolveEffectiveAppearance,
} from "./themes";

const EMPTY_GIT_CONFIG: GitConfigSettings = {
  scope: "global",
  userName: null,
  userEmail: null,
  defaultBranch: null,
  pullRebase: null,
  fetchPrune: null,
  coreAutocrlf: null,
  commitGpgsign: null,
  pushAutoSetupRemote: null,
};

export const SettingsModal: React.FC<{
  onRescanWorkspace: (newPath?: string) => void;
}> = ({ onRescanWorkspace }) => {
  const settings = useAppStore((s) => s.settings);
  const settingsInitialTab = useAppStore((s) => s.settingsInitialTab);
  const settingsFocusProject = useAppStore((s) => s.settingsFocusProject);
  const workspaceRepos = useAppStore((s) => s.workspaceRepos);
  const activeProjectRoot = useAppStore((s) => s.activeProjectRoot);

  const updateSettings = useAppStore((s) => s.updateSettings);
  const setProjectAppearance = useAppStore((s) => s.setProjectAppearance);
  const addWorkspaceFolder = useAppStore((s) => s.addWorkspaceFolder);
  const removeWorkspaceFolder = useAppStore((s) => s.removeWorkspaceFolder);
  const updateWorkspaceFolder = useAppStore((s) => s.updateWorkspaceFolder);
  const applyAmbientMode = useAppStore((s) => s.applyAmbientMode);
  const setSettingsOpen = useAppStore((s) => s.setSettingsOpen);
  const appendCommandEvent = useAppStore((s) => s.appendCommandEvent);
  const showToast = useAppStore((s) => s.showToast);
  const appVersion = useAppStore((s) => s.appVersion);
  const updateStatus = useAppStore((s) => s.updateStatus);
  const checkForUpdates = useAppStore((s) => s.checkForUpdates);
  const installAvailableUpdate = useAppStore((s) => s.installAvailableUpdate);

  const [tab, setTab] = useState<SettingsTab>(settingsInitialTab);
  const [selectedProject, setSelectedProject] = useState<string>(
    settingsFocusProject ?? activeProjectRoot ?? workspaceRepos[0]?.rootPath ?? ""
  );

  // Git Config Editor State
  const [gitScopeGlobal, setGitScopeGlobal] = useState(true);
  const [gitConfig, setGitConfig] = useState<GitConfigSettings>(EMPTY_GIT_CONFIG);
  const [gitLoading, setGitLoading] = useState(false);
  const [gitReady, setGitReady] = useState(false);
  const [gitSaving, setGitSaving] = useState(false);
  const [gitError, setGitError] = useState<string | null>(null);
  const [wsPathDraft, setWsPathDraft] = useState("");

  useEffect(() => {
    setTab(settingsInitialTab);
  }, [settingsInitialTab]);

  useEffect(() => {
    if (settingsFocusProject) {
      setSelectedProject(settingsFocusProject);
    } else if (!selectedProject) {
      setSelectedProject(activeProjectRoot ?? workspaceRepos[0]?.rootPath ?? "");
    }
  }, [activeProjectRoot, selectedProject, settingsFocusProject, workspaceRepos]);

  useEffect(() => {
    setWsPathDraft(settings.workspacePath);
  }, [settings.workspacePath]);

  useEffect(() => {
    if (tab !== "git") return;
    let cancelled = false;
    setGitLoading(true);
    // Saving values that were never loaded would clear the user's Git configuration.
    setGitReady(false);
    setGitError(null);
    void readGitConfig(activeProjectRoot, gitScopeGlobal)
      .then((cfg) => {
        if (cancelled) return;
        setGitConfig(cfg);
        setGitReady(true);
      })
      .catch((err) => {
        if (!cancelled) setGitError(String(err));
      })
      .finally(() => {
        if (!cancelled) setGitLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [tab, gitScopeGlobal, activeProjectRoot]);

  const activeAmbientSpec = getAmbientModeSpec(settings.ambientEffect);

  const selectedProjectKey = selectedProject ? normalizeProjectKey(selectedProject) : "";
  const selectedProjectOverride = selectedProjectKey
    ? settings.projectAppearances[selectedProjectKey]
    : undefined;
  const selectedProjectResolved = selectedProject
    ? resolveEffectiveAppearance(settings, selectedProject)
    : null;

  const handleSaveGitConfig = async (e: React.FormEvent) => {
    e.preventDefault();
    setGitSaving(true);
    setGitError(null);
    try {
      const res = await writeGitConfig(activeProjectRoot, gitScopeGlobal, gitConfig);
      appendCommandEvent(res.commandEvent);
      showToast("success", res.summary);
    } catch (err) {
      setGitError(String(err));
    } finally {
      setGitSaving(false);
    }
  };

  return (
    <Modal
      label="gCosmos Settings"
      onClose={() => setSettingsOpen(false)}
      className="settings-modal"
      style={{ width: "min(880px, 94vw)", maxHeight: "88vh" }}
    >
        <div className="topbar" style={{ borderBottom: "1px solid var(--border-subtle)" }}>
          <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <Settings size={16} color="var(--accent-coral)" />
            <strong>gCosmos Settings</strong>
          </div>
          <button className="btn" onClick={() => setSettingsOpen(false)} aria-label="Close settings" title="Close Settings">
            <X size={14} />
          </button>
        </div>

        <div className="settings-tabs">
          <button
            className={`mode-tab ${tab === "appearance" ? "active" : ""}`}
            onClick={() => setTab("appearance")}
          >
            <Palette size={13} /> Appearance &amp; Modes
          </button>
          <button
            className={`mode-tab ${tab === "projects" ? "active" : ""}`}
            onClick={() => setTab("projects")}
          >
            <FolderGit2 size={13} /> Project Themes ({Object.keys(settings.projectAppearances).length})
          </button>
          <button
            className={`mode-tab ${tab === "git" ? "active" : ""}`}
            onClick={() => setTab("git")}
          >
            <GitBranch size={13} /> Git &amp; Workspace
          </button>
        </div>

        <div className="modal-body" style={{ gap: 14 }}>
          {tab === "appearance" && (
            <>
              <div className="settings-section">
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8, flexWrap: "wrap" }}>
                  <div style={{ display: "flex", alignItems: "center", gap: 7 }}>
                    <Sparkles size={14} color="var(--accent-coral)" />
                    <span style={{ fontWeight: 700, fontSize: 12 }}>
                      Ambient &amp; Seasonal Modes
                    </span>
                  </div>
                  <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                    {AMBIENT_EFFECT_MODES.filter((m) => m.preset).map((mode) => {
                      const isPresetApplied =
                        settings.ambientEffect === mode.id &&
                        settings.theme === mode.preset?.themeId;
                      return (
                        <button
                          key={mode.id}
                          className={`btn ${isPresetApplied ? "btn-active" : "btn-primary"}`}
                          style={{ padding: "4px 10px", fontSize: 11 }}
                          onClick={() =>
                            applyAmbientMode(isPresetApplied ? "none" : mode.id, true)
                          }
                          title={mode.description}
                        >
                          {isPresetApplied
                            ? `Reset ${mode.shortLabel} Look`
                            : `Apply Full ${mode.shortLabel} Theme`}
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div className="settings-two-col">
                  <label className="field-label">
                    <span>Active Ambient Mode</span>
                    <select
                      className="repo-input"
                      value={settings.ambientEffect}
                      onChange={(e) =>
                        applyAmbientMode(e.target.value as AmbientEffect, false)
                      }
                    >
                      {AMBIENT_EFFECT_MODES.map((mode) => (
                        <option key={mode.id} value={mode.id}>
                          {mode.label}
                        </option>
                      ))}
                    </select>
                  </label>

                  {settings.ambientEffect !== "none" && (
                    <label className="field-label">
                      <span>
                        Effect Intensity:{" "}
                        <strong className="mono">
                          {Math.round(settings.ambientEffectIntensity * 100)}%
                        </strong>
                      </span>
                      <input
                        type="range"
                        min={15}
                        max={100}
                        step={5}
                        value={Math.round(settings.ambientEffectIntensity * 100)}
                        onChange={(e) =>
                          updateSettings({
                            ambientEffectIntensity: Number(e.target.value) / 100,
                          })
                        }
                      />
                    </label>
                  )}
                </div>

                <div style={{ fontSize: 11.5, color: "var(--text-secondary)" }}>
                  {activeAmbientSpec.description}
                </div>
              </div>

              <div className="settings-section">
                <div className="section-header" style={{ marginBottom: 4 }}>
                  <span>Global Color Theme (Cosmos, Developer &amp; macOS Classic)</span>
                </div>
                <div className="theme-swatch-picker large">
                  {THEME_PRESETS.map((t) => (
                    <button
                      key={t.id}
                      className={`theme-swatch-pill ${settings.theme === t.id ? "selected" : ""}`}
                      title={t.label}
                      onClick={() => updateSettings({ theme: t.id })}
                    >
                      <span
                        className="theme-dot-preview"
                        style={{
                          background: t.swatchBg,
                          color: t.swatchFg,
                          borderColor: t.swatchAccent,
                        }}
                      >
                        G
                      </span>
                      <span>{t.label}</span>
                    </button>
                  ))}
                </div>

                <div className="section-header" style={{ marginTop: 6, marginBottom: 2 }}>
                  <span>Global Accent Color</span>
                </div>
                <div style={{ display: "flex", alignItems: "center", gap: 7, flexWrap: "wrap" }}>
                  <button
                    className={`chip-btn ${!settings.accentColor ? "active" : ""}`}
                    onClick={() => updateSettings({ accentColor: null })}
                  >
                    Theme Default
                  </button>
                  {ACCENT_SWATCHES.map((sw) => (
                    <button
                      key={sw.id}
                      className={`accent-swatch-btn ${
                        settings.accentColor?.toLowerCase() === sw.color.toLowerCase()
                          ? "selected"
                          : ""
                      }`}
                      style={{ background: sw.color }}
                      title={sw.label}
                      onClick={() => updateSettings({ accentColor: sw.color })}
                    />
                  ))}
                </div>
              </div>

              <div className="settings-section">
                <div style={{ fontWeight: 700, fontSize: 12 }}>
                  Transparency &amp; Windows 11 Translucent Backdrop
                </div>

                <div className="settings-two-col">
                  <label className="field-label">
                    <span>
                      Surface Background Opacity:{" "}
                      <strong className="mono">{Math.round(settings.surfaceOpacity * 100)}%</strong>
                    </span>
                    <input
                      type="range"
                      min={20}
                      max={100}
                      step={1}
                      value={Math.round(settings.surfaceOpacity * 100)}
                      onChange={(e) =>
                        updateSettings({ surfaceOpacity: Number(e.target.value) / 100 })
                      }
                    />
                  </label>

                  <label className="field-label">
                    <span>Windows 11 Glass / Blur Backdrop</span>
                    <select
                      className="repo-input"
                      value={settings.backdropEffect}
                      onChange={(e) => {
                        const effect = e.target.value as BackdropEffect;
                        const patch: Partial<AppSettings> = { backdropEffect: effect };
                        if (effect !== "none" && settings.surfaceOpacity >= 0.99) {
                          patch.surfaceOpacity = 0.84;
                        }
                        updateSettings(patch);
                      }}
                    >
                      <option value="none">None (Clear)</option>
                      <option value="acrylic">Acrylic (Frosted Translucent Blur)</option>
                      <option value="mica">Mica (Wallpaper-Tinted Material)</option>
                      <option value="tabbed">Mica Alt / Tabbed</option>
                    </select>
                  </label>
                </div>

                <label style={{ display: "flex", alignItems: "center", gap: 8, fontSize: 12 }}>
                  <input
                    type="checkbox"
                    checked={settings.translucentChrome}
                    onChange={(e) => {
                      const checked = e.target.checked;
                      const patch: Partial<AppSettings> = { translucentChrome: checked };
                      if (checked && settings.surfaceOpacity >= 0.99) {
                        patch.surfaceOpacity = 0.84;
                      }
                      updateSettings(patch);
                    }}
                  />
                  Also make sidebar, tab bar &amp; top toolbar translucent
                </label>

                <label className="field-label" style={{ maxWidth: 220 }}>
                  <span>Code &amp; Diff Font Size (px)</span>
                  <input
                    type="number"
                    min={10}
                    max={18}
                    className="repo-input"
                    value={settings.monoFontSize}
                    onChange={(e) =>
                      updateSettings({
                        monoFontSize: Math.max(10, Math.min(18, Number(e.target.value) || 12)),
                      })
                    }
                  />
                </label>
              </div>
            </>
          )}

          {tab === "projects" && (
            <div className="settings-section">
              <div style={{ fontSize: 12, color: "var(--text-secondary)" }}>
                Customize color themes, accent colors, background opacity, and snowfall individually for each project (just like per-terminal themes in tCosmos).
              </div>

              <label className="field-label">
                <span>Select Project</span>
                <select
                  className="repo-input"
                  value={selectedProject}
                  onChange={(e) => setSelectedProject(e.target.value)}
                >
                  {workspaceRepos.map((r) => {
                    const hasCustom = Boolean(
                      settings.projectAppearances[normalizeProjectKey(r.rootPath)]
                    );
                    return (
                      <option key={r.rootPath} value={r.rootPath}>
                        {r.repoName} {hasCustom ? "★ (Custom)" : ""} — {r.rootPath}
                      </option>
                    );
                  })}
                </select>
              </label>

              {selectedProject && selectedProjectResolved ? (
                <>
                  <div
                    style={{
                      display: "flex",
                      alignItems: "center",
                      justifyContent: "space-between",
                      padding: "6px 10px",
                      borderRadius: 8,
                      background: "rgba(var(--bg-obsidian-rgb), 0.7)",
                      border: `1px solid ${selectedProjectResolved.accentPrimary}`,
                    }}
                  >
                    <span style={{ display: "flex", alignItems: "center", gap: 8, fontSize: 12 }}>
                      <span
                        className="project-color-dot"
                        style={{ background: selectedProjectResolved.accentPrimary }}
                      />
                      <strong>{selectedProjectResolved.theme.label}</strong>
                      <span className="badge">
                        {Math.round(selectedProjectResolved.surfaceOpacity * 100)}% opacity
                      </span>
                      {selectedProjectResolved.ambientEffect === "snowfall" && (
                        <span className="badge badge-violet">Snowfall</span>
                      )}
                    </span>
                    <button
                      className="btn"
                      style={{ padding: "3px 8px", fontSize: 11 }}
                      onClick={() => setProjectAppearance(selectedProject, null)}
                    >
                      <RotateCcw size={11} /> Reset Project to Global
                    </button>
                  </div>

                  <div className="section-header" style={{ marginBottom: 2 }}>
                    <span>Project Color Theme</span>
                  </div>
                  <div className="theme-swatch-picker large">
                    <button
                      className={`theme-swatch-pill ${
                        !selectedProjectOverride?.themeId ? "selected" : ""
                      }`}
                      onClick={() => setProjectAppearance(selectedProject, { themeId: null })}
                    >
                      <span>Inherit Global</span>
                    </button>
                    {THEME_PRESETS.map((t) => (
                      <button
                        key={t.id}
                        className={`theme-swatch-pill ${
                          selectedProjectOverride?.themeId === t.id ? "selected" : ""
                        }`}
                        onClick={() => setProjectAppearance(selectedProject, { themeId: t.id })}
                      >
                        <span
                          className="theme-dot-preview"
                          style={{
                            background: t.swatchBg,
                            color: t.swatchFg,
                            borderColor: t.swatchAccent,
                          }}
                        >
                          G
                        </span>
                        <span>{t.label}</span>
                      </button>
                    ))}
                  </div>

                  <div className="section-header" style={{ marginBottom: 2 }}>
                    <span>Project Accent Color</span>
                  </div>
                  <div style={{ display: "flex", alignItems: "center", gap: 7, flexWrap: "wrap" }}>
                    <button
                      className={`chip-btn ${
                        !selectedProjectOverride?.accentColor ? "active" : ""
                      }`}
                      onClick={() => setProjectAppearance(selectedProject, { accentColor: null })}
                    >
                      Inherit Global
                    </button>
                    {ACCENT_SWATCHES.map((sw) => (
                      <button
                        key={sw.id}
                        className={`accent-swatch-btn ${
                          selectedProjectOverride?.accentColor?.toLowerCase() ===
                          sw.color.toLowerCase()
                            ? "selected"
                            : ""
                        }`}
                        style={{ background: sw.color }}
                        title={sw.label}
                        onClick={() =>
                          setProjectAppearance(selectedProject, { accentColor: sw.color })
                        }
                      />
                    ))}
                  </div>

                  <div className="settings-two-col">
                    <label className="field-label">
                      <span>
                        Project Opacity:{" "}
                        <strong className="mono">
                          {selectedProjectOverride?.surfaceOpacity != null
                            ? `${Math.round(selectedProjectOverride.surfaceOpacity * 100)}%`
                            : "Inherit Global"}
                        </strong>
                      </span>
                      <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                        <input
                          type="range"
                          min={20}
                          max={100}
                          step={1}
                          style={{ flex: 1 }}
                          value={Math.round(
                            (selectedProjectOverride?.surfaceOpacity ?? settings.surfaceOpacity) *
                              100
                          )}
                          onChange={(e) =>
                            setProjectAppearance(selectedProject, {
                              surfaceOpacity: Number(e.target.value) / 100,
                            })
                          }
                        />
                        {selectedProjectOverride?.surfaceOpacity != null && (
                          <button
                            className="chip-btn"
                            onClick={() =>
                              setProjectAppearance(selectedProject, { surfaceOpacity: null })
                            }
                          >
                            Reset
                          </button>
                        )}
                      </div>
                    </label>

                    <label className="field-label">
                      <span>Project Ambient Mode Override</span>
                      <select
                        className="repo-input"
                        value={selectedProjectOverride?.ambientEffect ?? "inherit"}
                        onChange={(e) => {
                          const v = e.target.value;
                          setProjectAppearance(selectedProject, {
                            ambientEffect: v === "inherit" ? null : (v as AmbientEffect),
                          });
                        }}
                      >
                        <option value="inherit">Inherit Global</option>
                        {AMBIENT_EFFECT_MODES.map((mode) => (
                          <option key={mode.id} value={mode.id}>
                            {mode.label}
                          </option>
                        ))}
                      </select>
                    </label>
                  </div>
                </>
              ) : (
                <div className="muted-empty">No workspace repositories scanned yet.</div>
              )}
            </div>
          )}

          {tab === "git" && (
            <>
              <form className="settings-section" onSubmit={(e) => void handleSaveGitConfig(e)}>
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8 }}>
                  <div style={{ fontWeight: 700, fontSize: 12 }}>
                    Git Configuration ({gitScopeGlobal ? "Global ~/.gitconfig" : "Repository .git/config"})
                  </div>
                  <div className="mode-tabs" style={{ padding: 1 }}>
                    <button
                      type="button"
                      className={`mode-tab ${gitScopeGlobal ? "active" : ""}`}
                      style={{ padding: "3px 8px", fontSize: 11 }}
                      onClick={() => setGitScopeGlobal(true)}
                    >
                      Global
                    </button>
                    <button
                      type="button"
                      className={`mode-tab ${!gitScopeGlobal ? "active" : ""}`}
                      style={{ padding: "3px 8px", fontSize: 11 }}
                      disabled={!activeProjectRoot}
                      onClick={() => setGitScopeGlobal(false)}
                    >
                      Current Repo
                    </button>
                  </div>
                </div>

                {gitError && <div className="error-banner" style={{ margin: 0 }}>{gitError}</div>}

                {gitLoading ? (
                  <div className="muted-empty">Reading git config...</div>
                ) : (
                  <>
                    <div className="settings-two-col">
                      <label className="field-label">
                        <span>user.name</span>
                        <input
                          className="repo-input"
                          placeholder="Your Name"
                          value={gitConfig.userName ?? ""}
                          onChange={(e) =>
                            setGitConfig({ ...gitConfig, userName: e.target.value || null })
                          }
                        />
                      </label>
                      <label className="field-label">
                        <span>user.email</span>
                        <input
                          className="repo-input"
                          placeholder="you@example.com"
                          value={gitConfig.userEmail ?? ""}
                          onChange={(e) =>
                            setGitConfig({ ...gitConfig, userEmail: e.target.value || null })
                          }
                        />
                      </label>
                    </div>

                    <div className="settings-three-col">
                      <label className="field-label">
                        <span>init.defaultBranch</span>
                        <input
                          className="repo-input"
                          placeholder="main"
                          value={gitConfig.defaultBranch ?? ""}
                          onChange={(e) =>
                            setGitConfig({ ...gitConfig, defaultBranch: e.target.value || null })
                          }
                        />
                      </label>
                      <label className="field-label">
                        <span>pull.rebase</span>
                        <select
                          className="repo-input"
                          value={gitConfig.pullRebase ?? ""}
                          onChange={(e) =>
                            setGitConfig({ ...gitConfig, pullRebase: e.target.value || null })
                          }
                        >
                          <option value="">Unset</option>
                          <option value="false">false (merge)</option>
                          <option value="true">true (rebase)</option>
                          <option value="merges">merges</option>
                        </select>
                      </label>
                      <label className="field-label">
                        <span>fetch.prune</span>
                        <select
                          className="repo-input"
                          value={gitConfig.fetchPrune ?? ""}
                          onChange={(e) =>
                            setGitConfig({ ...gitConfig, fetchPrune: e.target.value || null })
                          }
                        >
                          <option value="">Unset</option>
                          <option value="true">true</option>
                          <option value="false">false</option>
                        </select>
                      </label>
                    </div>

                    <div className="settings-three-col">
                      <label className="field-label">
                        <span>core.autocrlf</span>
                        <select
                          className="repo-input"
                          value={gitConfig.coreAutocrlf ?? ""}
                          onChange={(e) =>
                            setGitConfig({ ...gitConfig, coreAutocrlf: e.target.value || null })
                          }
                        >
                          <option value="">Unset</option>
                          <option value="true">true</option>
                          <option value="input">input</option>
                          <option value="false">false</option>
                        </select>
                      </label>
                      <label className="field-label">
                        <span>commit.gpgsign</span>
                        <select
                          className="repo-input"
                          value={gitConfig.commitGpgsign ?? ""}
                          onChange={(e) =>
                            setGitConfig({ ...gitConfig, commitGpgsign: e.target.value || null })
                          }
                        >
                          <option value="">Unset</option>
                          <option value="true">true</option>
                          <option value="false">false</option>
                        </select>
                      </label>
                      <label className="field-label">
                        <span>push.autoSetupRemote</span>
                        <select
                          className="repo-input"
                          value={gitConfig.pushAutoSetupRemote ?? ""}
                          onChange={(e) =>
                            setGitConfig({
                              ...gitConfig,
                              pushAutoSetupRemote: e.target.value || null,
                            })
                          }
                        >
                          <option value="">Unset</option>
                          <option value="true">true</option>
                          <option value="false">false</option>
                        </select>
                      </label>
                    </div>

                    <div style={{ display: "flex", justifyContent: "flex-end" }}>
                      <button className="btn btn-primary" type="submit" disabled={gitSaving || !gitReady}>
                        <Save size={13} />
                        {gitSaving ? "Saving..." : "Save Git Config"}
                      </button>
                    </div>
                  </>
                )}
              </form>

              <div className="settings-section">
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8 }}>
                  <div>
                    <div style={{ fontWeight: 700, fontSize: 12 }}>
                      Spaces (Workspace Folders &amp; Recursive Discovery)
                    </div>
                    <div style={{ fontSize: 11, color: "var(--text-muted)" }}>
                      Add multiple root folders and scan nested subfolders up to their configured depth.
                    </div>
                  </div>
                  <div style={{ display: "flex", gap: 6 }}>
                    <button
                      type="button"
                      className="btn"
                      onClick={() => onRescanWorkspace()}
                    >
                      <RefreshCw size={12} /> Rescan All Spaces
                    </button>
                  </div>
                </div>

                <div style={{ display: "flex", flexDirection: "column", gap: 6 }}>
                  {settings.workspaceFolders.map((folder) => (
                    <div
                      key={folder.id}
                      style={{
                        display: "flex",
                        alignItems: "center",
                        gap: 8,
                        padding: "6px 8px",
                        borderRadius: 7,
                        border: "1px solid var(--border-subtle)",
                        background: "rgba(var(--bg-obsidian-rgb), 0.5)",
                      }}
                    >
                      <FolderTree size={14} color="var(--accent-coral)" />
                      <input
                        className="repo-input"
                        style={{ width: 140, flex: "0 0 140px" }}
                        value={folder.name}
                        onChange={(e) =>
                          updateWorkspaceFolder(folder.id, { name: e.target.value })
                        }
                      />
                      <span
                        className="mono"
                        style={{
                          flex: 1,
                          fontSize: 11,
                          color: "var(--text-muted)",
                          overflow: "hidden",
                          textOverflow: "ellipsis",
                          whiteSpace: "nowrap",
                        }}
                        title={folder.path}
                      >
                        {folder.path}
                      </span>
                      <select
                        className="repo-input"
                        style={{ width: 98, flex: "0 0 98px" }}
                        value={folder.maxDepth}
                        onChange={(e) => {
                          updateWorkspaceFolder(folder.id, {
                            maxDepth: Number(e.target.value) || 3,
                          });
                          onRescanWorkspace();
                        }}
                      >
                        {[1, 2, 3, 4, 5].map((d) => (
                          <option key={d} value={d}>
                            Depth {d}
                          </option>
                        ))}
                      </select>
                      <button
                        type="button"
                        className="btn-icon"
                        disabled={settings.workspaceFolders.length <= 1}
                        title="Remove Space"
                        onClick={() => removeWorkspaceFolder(folder.id)}
                      >
                        <Trash2 size={13} color="var(--accent-rose)" />
                      </button>
                    </div>
                  ))}
                </div>

                <div style={{ display: "flex", gap: 6 }}>
                  <input
                    className="repo-input"
                    placeholder="Add folder path (e.g. D:\clients or E:\oss)..."
                    value={wsPathDraft}
                    onChange={(e) => setWsPathDraft(e.target.value)}
                  />
                  <button
                    type="button"
                    className="btn"
                    onClick={() => {
                      const clean = wsPathDraft.trim();
                      if (!clean) return;
                      addWorkspaceFolder(clean);
                      setWsPathDraft("");
                      onRescanWorkspace();
                    }}
                  >
                    Add Path
                  </button>
                  <button
                    type="button"
                    className="btn btn-primary"
                    onClick={async () => {
                      try {
                        const chosen = await pickFolderDialog(
                          settings.workspaceFolders[0]?.path
                        );
                        if (chosen) {
                          addWorkspaceFolder(chosen);
                          onRescanWorkspace();
                        }
                      } catch (err) {
                        showToast("error", `The folder dialog could not open: ${String(err)}`);
                      }
                    }}
                  >
                    <FolderPlus size={13} /> Browse Folder...
                  </button>
                </div>

                <div className="settings-three-col">
                  <label className="field-label">
                    <span>Commit Graph Limit</span>
                    <input
                      type="number"
                      min={50}
                      max={2000}
                      step={50}
                      className="repo-input"
                      value={settings.commitLimit}
                      onChange={(e) =>
                        updateSettings({
                          commitLimit: Math.max(50, Math.min(2000, Number(e.target.value) || 300)),
                        })
                      }
                    />
                  </label>

                  <label className="field-label">
                    <span>Background Auto-Fetch</span>
                    <select
                      className="repo-input"
                      value={settings.autoFetchMinutes}
                      onChange={(e) =>
                        updateSettings({ autoFetchMinutes: Number(e.target.value) || 0 })
                      }
                    >
                      <option value={0}>Manual only</option>
                      <option value={5}>Every 5 minutes</option>
                      <option value={15}>Every 15 minutes</option>
                      <option value={30}>Every 30 minutes</option>
                    </select>
                  </label>

                  <label className="field-label">
                    <span>Preferred Terminal App</span>
                    <select
                      className="repo-input"
                      value={settings.preferredTerminal}
                      onChange={(e) =>
                        updateSettings({
                          preferredTerminal: e.target.value as AppSettings["preferredTerminal"],
                        })
                      }
                    >
                      <option value="tcosmos">tCosmos (Cosmos Terminal)</option>
                      <option value="terminal">Windows Terminal (wt)</option>
                      <option value="powershell">PowerShell</option>
                    </select>
                  </label>
                </div>

                <div className="settings-two-col">
                  <label className="field-label">
                    <span>Default Diff View</span>
                    <select
                      className="repo-input"
                      value={settings.defaultDiffMode}
                      onChange={(e) =>
                        updateSettings({
                          defaultDiffMode: e.target.value as "unified" | "split",
                        })
                      }
                    >
                      <option value="unified">Unified</option>
                      <option value="split">Side-by-Side Split</option>
                    </select>
                  </label>

                  <div style={{ display: "flex", flexDirection: "column", justifyContent: "center", gap: 8 }}>
                    <label style={{ display: "flex", alignItems: "center", gap: 8, fontSize: 12 }}>
                      <input
                        type="checkbox"
                        checked={settings.autoLoadPrsAndWorktrees}
                        onChange={(e) =>
                          updateSettings({ autoLoadPrsAndWorktrees: e.target.checked })
                        }
                      />
                      Auto-load Open PRs &amp; Worktrees when switching projects
                    </label>
                    <label style={{ display: "flex", alignItems: "center", gap: 8, fontSize: 12 }}>
                      <input
                        type="checkbox"
                        checked={settings.defaultPullRebase}
                        onChange={(e) =>
                          updateSettings({ defaultPullRebase: e.target.checked })
                        }
                      />
                      Use rebase when clicking Pull in Topbar
                    </label>
                  </div>
                </div>
              </div>

              <div className="settings-section">
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 10 }}>
                  <div>
                    <div style={{ fontWeight: 700, fontSize: 12 }}>
                      Software Updates (GitHub Releases)
                    </div>
                    <div style={{ fontSize: 11, color: "var(--text-muted)" }}>
                      Installed: <strong className="mono">v{appVersion}</strong> ·{" "}
                      {updateStatus.state === "idle" && "Checks stoicul/gCosmos releases automatically."}
                      {updateStatus.state === "checking" && "Checking GitHub Releases..."}
                      {updateStatus.state === "upToDate" &&
                        `Up to date (checked ${new Date(updateStatus.checkedAt).toLocaleTimeString()})`}
                      {updateStatus.state === "available" &&
                        `Update v${updateStatus.release.version} ready (${updateStatus.release.assetName}).`}
                      {updateStatus.state === "downloading" &&
                        `Downloading v${updateStatus.release.version}...`}
                      {updateStatus.state === "installing" &&
                        `Installing v${updateStatus.release.version} and restarting...`}
                      {updateStatus.state === "failed" &&
                        `Update error: ${updateStatus.message}`}
                    </div>
                  </div>
                  <div style={{ display: "flex", gap: 6 }}>
                    {(updateStatus.state === "available" ||
                      (updateStatus.state === "failed" && updateStatus.release)) && (
                      <button
                        type="button"
                        className="btn btn-primary"
                        onClick={() => void installAvailableUpdate()}
                      >
                        <ArrowDownCircle size={13} /> Install &amp; Restart
                      </button>
                    )}
                    <button
                      type="button"
                      className="btn"
                      disabled={
                        updateStatus.state === "checking" ||
                        updateStatus.state === "downloading" ||
                        updateStatus.state === "installing"
                      }
                      onClick={() => void checkForUpdates(true)}
                    >
                      <RefreshCw size={12} />{" "}
                      {updateStatus.state === "checking" ? "Checking..." : "Check for Updates"}
                    </button>
                  </div>
                </div>
              </div>
            </>
          )}
        </div>

        <div className="topbar" style={{ borderTop: "1px solid var(--border-subtle)", borderBottom: "none", justifyContent: "flex-end" }}>
          <button
            className="btn btn-primary"
            onClick={() => {
              void saveAppSettings(useAppStore.getState().settings).catch(() => {});
              setSettingsOpen(false);
            }}
          >
            Done
          </button>
        </div>
    </Modal>
  );
};
