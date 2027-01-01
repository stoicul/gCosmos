use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;
use tauri::{AppHandle, Emitter, State};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

pub const REPO_OWNER: &str = "stoicul";
pub const REPO_NAME: &str = "gCosmos";

static UNIQUE_COUNTER: AtomicU64 = AtomicU64::new(1);

fn unique_stamp() -> String {
    let ts = chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0);
    let seq = UNIQUE_COUNTER.fetch_add(1, Ordering::Relaxed);
    format!("{ts}-{seq}")
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct SemVer {
    pub major: u64,
    pub minor: u64,
    pub patch: u64,
}

impl SemVer {
    pub fn parse(raw: &str) -> Option<Self> {
        let mut s = raw.trim();
        for prefix in [
            "windows-v",
            "macos-v",
            "windows-",
            "macos-",
            "v",
            "V",
        ] {
            if let Some(rest) = s.strip_prefix(prefix) {
                s = rest;
                break;
            }
        }
        if let Some((head, _)) = s.split_once('-') {
            s = head;
        }
        if let Some((head, _)) = s.split_once('+') {
            s = head;
        }
        let parts: Vec<&str> = s.split('.').collect();
        if parts.len() < 2 || parts.len() > 3 {
            return None;
        }
        let major: u64 = parts[0].parse().ok()?;
        let minor: u64 = parts[1].parse().ok()?;
        let patch: u64 = if parts.len() == 3 {
            parts[2].parse().ok()?
        } else {
            0
        };
        Some(Self {
            major,
            minor,
            patch,
        })
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct GitHubReleaseAsset {
    pub name: String,
    pub browser_download_url: String,
    pub size: u64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct GitHubRelease {
    pub tag_name: String,
    pub body: Option<String>,
    pub draft: bool,
    pub prerelease: bool,
    pub html_url: String,
    pub assets: Vec<GitHubReleaseAsset>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct AvailableRelease {
    pub version: String,
    pub tag_name: String,
    pub release_notes: String,
    pub html_url: String,
    pub asset_name: String,
    pub download_url: String,
    pub asset_size: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateProgressEvent {
    pub stage: String,
    pub version: String,
    pub message: Option<String>,
}

pub struct UpdaterState {
    cached_etag: Mutex<Option<String>>,
    cached_releases: Mutex<Vec<GitHubRelease>>,
}

impl Default for UpdaterState {
    fn default() -> Self {
        Self {
            cached_etag: Mutex::new(None),
            cached_releases: Mutex::new(Vec::new()),
        }
    }
}

pub fn is_eligible_windows_tag(tag_name: &str) -> bool {
    let lower = tag_name.trim().to_lowercase();
    if lower.starts_with("macos-") {
        return false;
    }
    lower.starts_with("windows-v") || lower.starts_with('v')
}

pub fn select_latest_windows_release(
    releases: &[GitHubRelease],
    current_version: &str,
) -> Option<AvailableRelease> {
    let current = SemVer::parse(current_version).unwrap_or(SemVer {
        major: 0,
        minor: 0,
        patch: 0,
    });
    let mut best: Option<(SemVer, AvailableRelease)> = None;

    for release in releases {
        if release.draft || release.prerelease {
            continue;
        }
        if !is_eligible_windows_tag(&release.tag_name) {
            continue;
        }
        let Some(ver) = SemVer::parse(&release.tag_name) else {
            continue;
        };
        if ver <= current {
            continue;
        }
        let Some(asset) = pick_windows_asset(&release.assets) else {
            continue;
        };

        let candidate = AvailableRelease {
            version: format!("{}.{}.{}", ver.major, ver.minor, ver.patch),
            tag_name: release.tag_name.clone(),
            release_notes: release.body.as_deref().unwrap_or("").trim().to_string(),
            html_url: release.html_url.clone(),
            asset_name: asset.name.clone(),
            download_url: asset.browser_download_url.clone(),
            asset_size: asset.size,
        };

        match &best {
            Some((best_ver, _)) if ver <= *best_ver => {}
            _ => best = Some((ver, candidate)),
        }
    }

    best.map(|(_, rel)| rel)
}

pub fn pick_windows_asset(assets: &[GitHubReleaseAsset]) -> Option<&GitHubReleaseAsset> {
    let candidates: Vec<&GitHubReleaseAsset> = assets
        .iter()
        .filter(|a| !a.browser_download_url.is_empty())
        .collect();

    // 1. Exact desktop executable (direct binary swap)
    if let Some(desktop_exe) = candidates.iter().copied().find(|a| {
        let lower = a.name.to_lowercase();
        lower == "gcosmos-desktop.exe" || lower == "gcosmos.exe"
    }) {
        return Some(desktop_exe);
    }

    // 2. Any Windows ZIP archive
    if let Some(win_zip) = candidates.iter().copied().find(|a| {
        let lower = a.name.to_lowercase();
        lower.ends_with(".zip")
            && (lower.contains("windows") || lower.contains("x64") || lower.contains("gcosmos"))
            && !lower.contains("macos")
            && !lower.contains("darwin")
    }) {
        return Some(win_zip);
    }

    // 3. Standalone .exe excluding probe and setup installer unless no direct exe exists
    if let Some(portable_exe) = candidates.iter().copied().find(|a| {
        let lower = a.name.to_lowercase();
        lower.ends_with(".exe")
            && !lower.contains("probe")
            && !lower.contains("setup")
            && !lower.contains("installer")
    }) {
        return Some(portable_exe);
    }

    // 4. NSIS setup executable fallback
    if let Some(setup_exe) = candidates.iter().copied().find(|a| {
        let lower = a.name.to_lowercase();
        lower.ends_with(".exe") && !lower.contains("probe")
    }) {
        return Some(setup_exe);
    }

    None
}

fn hidden_command(program: &str) -> Command {
    #[allow(unused_mut)]
    let mut cmd = Command::new(program);
    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);
    cmd
}

#[tauri::command]
pub fn updater_app_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

#[tauri::command]
pub async fn updater_check(
    force: bool,
    state: State<'_, UpdaterState>,
) -> Result<Option<AvailableRelease>, String> {
    let etag = if force {
        None
    } else {
        state.cached_etag.lock().ok().and_then(|g| g.clone())
    };
    let current_version = updater_app_version();

    let result = tauri::async_runtime::spawn_blocking(move || {
        fetch_releases_blocking(&current_version, etag.as_deref())
    })
    .await
    .map_err(|e| e.to_string())??;

    match result {
        FetchResult::NotModified => {
            let releases = state
                .cached_releases
                .lock()
                .map_err(|_| "Updater lock poisoned".to_string())?;
            Ok(select_latest_windows_release(
                &releases,
                &updater_app_version(),
            ))
        }
        FetchResult::Updated {
            etag: new_etag,
            releases,
        } => {
            if let Ok(mut guard) = state.cached_etag.lock() {
                *guard = new_etag;
            }
            if let Ok(mut guard) = state.cached_releases.lock() {
                *guard = releases.clone();
            }
            Ok(select_latest_windows_release(
                &releases,
                &updater_app_version(),
            ))
        }
    }
}

#[tauri::command]
pub async fn updater_install_and_restart(
    app: AppHandle,
    release: AvailableRelease,
) -> Result<(), String> {
    let current_exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let install_dir = current_exe
        .parent()
        .ok_or_else(|| "Cannot determine installation directory".to_string())?
        .to_path_buf();

    let _ = app.emit(
        "updater-progress",
        UpdateProgressEvent {
            stage: "downloading".to_string(),
            version: release.version.clone(),
            message: Some(format!("Downloading {}", release.asset_name)),
        },
    );

    let rel_clone = release.clone();
    let app_clone = app.clone();
    let exe_clone = current_exe.clone();
    let install_dir_clone = install_dir.clone();

    tauri::async_runtime::spawn_blocking(move || {
        let prepared = download_and_prepare(&rel_clone)?;
        let _ = app_clone.emit(
            "updater-progress",
            UpdateProgressEvent {
                stage: "installing".to_string(),
                version: rel_clone.version.clone(),
                message: Some("Applying update and restarting gCosmos...".to_string()),
            },
        );
        spawn_replace_and_relaunch(&prepared, &exe_clone, &install_dir_clone)
    })
    .await
    .map_err(|e| e.to_string())??;

    app.exit(0);
    Ok(())
}

enum FetchResult {
    NotModified,
    Updated {
        etag: Option<String>,
        releases: Vec<GitHubRelease>,
    },
}

fn fetch_releases_blocking(
    current_version: &str,
    etag: Option<&str>,
) -> Result<FetchResult, String> {
    let work_dir = std::env::temp_dir().join(format!("gcosmos-check-{}", unique_stamp()));
    fs::create_dir_all(&work_dir).map_err(|e| e.to_string())?;
    let headers_path = work_dir.join("headers.txt");
    let body_path = work_dir.join("releases.json");

    let url = format!(
        "https://api.github.com/repos/{}/{}/releases?per_page=30",
        REPO_OWNER, REPO_NAME
    );

    let mut args = vec![
        "-sS".to_string(),
        "-L".to_string(),
        "--max-time".to_string(),
        "20".to_string(),
        "-H".to_string(),
        "Accept: application/vnd.github+json".to_string(),
        "-H".to_string(),
        format!("User-Agent: gCosmos-Windows/{}", current_version),
        "-D".to_string(),
        headers_path.to_string_lossy().to_string(),
        "-o".to_string(),
        body_path.to_string_lossy().to_string(),
        "-w".to_string(),
        "%{http_code}".to_string(),
    ];
    if let Some(tag) = etag {
        args.push("-H".to_string());
        args.push(format!("If-None-Match: {tag}"));
    }
    args.push(url);

    let output = hidden_command("curl.exe")
        .args(&args)
        .output()
        .map_err(|e| format!("Failed to invoke curl.exe: {e}"))?;

    let status_str = String::from_utf8_lossy(&output.stdout).trim().to_string();
    let status: u16 = status_str.parse().unwrap_or(0);

    if !output.status.success() && status == 0 {
        let _ = fs::remove_dir_all(&work_dir);
        return Err(format!(
            "Update check request failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        ));
    }

    if status == 304 {
        let _ = fs::remove_dir_all(&work_dir);
        return Ok(FetchResult::NotModified);
    }

    if !(200..=299).contains(&status) {
        let _ = fs::remove_dir_all(&work_dir);
        return Err(format!("GitHub Releases returned HTTP {status}."));
    }

    let headers_raw = fs::read_to_string(&headers_path).unwrap_or_default();
    let new_etag = headers_raw.lines().find_map(|line| {
        let (k, v) = line.split_once(':')?;
        if k.trim().eq_ignore_ascii_case("etag") {
            Some(v.trim().to_string())
        } else {
            None
        }
    });

    let body = fs::read_to_string(&body_path).map_err(|e| e.to_string())?;
    let _ = fs::remove_dir_all(&work_dir);
    let releases: Vec<GitHubRelease> =
        serde_json::from_str(&body).map_err(|e| format!("Invalid GitHub releases JSON: {e}"))?;

    Ok(FetchResult::Updated {
        etag: new_etag,
        releases,
    })
}

enum PreparedUpdate {
    DirectExe {
        work_dir: PathBuf,
        new_exe: PathBuf,
    },
    SetupInstaller {
        work_dir: PathBuf,
        installer_exe: PathBuf,
    },
}

/// Only this project's own GitHub release files may be downloaded and run.
fn validate_release_asset(release: &AvailableRelease) -> Result<(), String> {
    let prefix = format!("https://github.com/{REPO_OWNER}/{REPO_NAME}/releases/download/");
    let from_repo = release
        .download_url
        .get(..prefix.len())
        .is_some_and(|start| start.eq_ignore_ascii_case(&prefix));
    if !from_repo || release.download_url.contains("..") {
        return Err("The update does not come from the gCosmos releases page.".to_string());
    }
    let name = &release.asset_name;
    let plain = !name.is_empty()
        && !name.starts_with('.')
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-' | ' ' | '+'));
    if !plain {
        return Err(format!("The update has an unexpected file name: {name}"));
    }
    Ok(())
}

fn download_and_prepare(release: &AvailableRelease) -> Result<PreparedUpdate, String> {
    validate_release_asset(release)?;
    let work_dir = std::env::temp_dir().join(format!("gcosmos-update-{}", unique_stamp()));
    fs::create_dir_all(&work_dir).map_err(|e| e.to_string())?;

    let asset_path = work_dir.join(&release.asset_name);
    let status_out = hidden_command("curl.exe")
        .args([
            "-sS",
            "-L",
            "--proto",
            "=https",
            "--proto-redir",
            "=https",
            "--connect-timeout",
            "20",
            "--max-time",
            "600",
            "-H",
            &format!("User-Agent: gCosmos-Windows/{}", updater_app_version()),
            "-o",
            &asset_path.to_string_lossy(),
            "-w",
            "%{http_code}",
            &release.download_url,
        ])
        .output()
        .map_err(|e| format!("Failed to invoke curl.exe: {e}"))?;

    let status: u16 = String::from_utf8_lossy(&status_out.stdout)
        .trim()
        .parse()
        .unwrap_or(0);
    if !status_out.status.success() || !(200..=299).contains(&status) {
        let _ = fs::remove_dir_all(&work_dir);
        return Err(format!(
            "Failed to download update asset (HTTP {status}). {}",
            String::from_utf8_lossy(&status_out.stderr).trim()
        ));
    }
    let received = fs::metadata(&asset_path).map(|m| m.len()).unwrap_or(0);
    if release.asset_size > 0 && received != release.asset_size {
        let _ = fs::remove_dir_all(&work_dir);
        return Err(format!(
            "The update download is incomplete ({received} of {} bytes). Try again.",
            release.asset_size
        ));
    }

    let lower_name = release.asset_name.to_lowercase();
    if lower_name.ends_with(".exe") {
        let header = fs::read(&asset_path).unwrap_or_default();
        if header.len() < 2 || &header[..2] != b"MZ" {
            return Err(format!(
                "Downloaded file '{}' is not a valid Windows executable.",
                release.asset_name
            ));
        }
        if lower_name.contains("setup") || lower_name.contains("installer") {
            return Ok(PreparedUpdate::SetupInstaller {
                work_dir,
                installer_exe: asset_path,
            });
        }
        return Ok(PreparedUpdate::DirectExe {
            work_dir,
            new_exe: asset_path,
        });
    }

    if lower_name.ends_with(".zip") {
        let extract_dir = work_dir.join("extracted");
        fs::create_dir_all(&extract_dir).map_err(|e| e.to_string())?;

        let ps_cmd = format!(
            "Expand-Archive -LiteralPath '{}' -DestinationPath '{}' -Force",
            asset_path.to_string_lossy().replace('\'', "''"),
            extract_dir.to_string_lossy().replace('\'', "''"),
        );
        let unzip = hidden_command("powershell.exe")
            .args(["-NoProfile", "-NonInteractive", "-Command", &ps_cmd])
            .output()
            .map_err(|e| format!("Failed to extract update ZIP: {e}"))?;
        if !unzip.status.success() {
            return Err(format!(
                "PowerShell Expand-Archive failed: {}",
                String::from_utf8_lossy(&unzip.stderr).trim()
            ));
        }

        let Some(new_exe) = find_windows_exe(&extract_dir) else {
            return Err(format!(
                "No gCosmos executable found inside {}.",
                release.asset_name
            ));
        };
        let header = fs::read(&new_exe).unwrap_or_default();
        if header.len() < 2 || &header[..2] != b"MZ" {
            return Err("Extracted executable has invalid PE header.".to_string());
        }

        return Ok(PreparedUpdate::DirectExe { work_dir, new_exe });
    }

    Err(format!(
        "Unsupported update package format: {}",
        release.asset_name
    ))
}

fn find_windows_exe(dir: &Path) -> Option<PathBuf> {
    let mut fallback: Option<PathBuf> = None;
    let Ok(entries) = fs::read_dir(dir) else {
        return None;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            if let Some(found) = find_windows_exe(&path) {
                return Some(found);
            }
            continue;
        }
        let name = path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_lowercase();
        if name == "gcosmos-desktop.exe" || name == "gcosmos.exe" {
            return Some(path);
        }
        if name.ends_with(".exe") && !name.contains("probe") && fallback.is_none() {
            fallback = Some(path);
        }
    }
    fallback
}

fn spawn_replace_and_relaunch(
    prepared: &PreparedUpdate,
    target_exe: &Path,
    install_dir: &Path,
) -> Result<(), String> {
    let probe_path = install_dir.join(format!(".gcosmos-write-probe-{}", unique_stamp()));
    if let Err(err) = fs::write(&probe_path, b"ok") {
        return Err(format!(
            "Cannot write to {} to apply update ({err}).",
            install_dir.display()
        ));
    }
    let _ = fs::remove_file(&probe_path);

    let pid = std::process::id();
    let (work_dir, script_content) = match prepared {
        PreparedUpdate::DirectExe { work_dir, new_exe } => {
            let script = format!(
                r#"$pidToWait = {pid}
$targetExe = '{target}'
$newExe = '{new_exe}'
$workDir = '{work_dir}'
for ($i = 0; $i -lt 150; $i++) {{
  if (-not (Get-Process -Id $pidToWait -ErrorAction SilentlyContinue)) {{ break }}
  Start-Sleep -Milliseconds 100
}}
Copy-Item -LiteralPath $newExe -Destination $targetExe -Force
Start-Process -FilePath $targetExe
Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
"#,
                pid = pid,
                target = target_exe.to_string_lossy().replace('\'', "''"),
                new_exe = new_exe.to_string_lossy().replace('\'', "''"),
                work_dir = work_dir.to_string_lossy().replace('\'', "''"),
            );
            (work_dir, script)
        }
        PreparedUpdate::SetupInstaller {
            work_dir,
            installer_exe,
        } => {
            let script = format!(
                r#"$pidToWait = {pid}
$targetExe = '{target}'
$installer = '{installer}'
$workDir = '{work_dir}'
for ($i = 0; $i -lt 150; $i++) {{
  if (-not (Get-Process -Id $pidToWait -ErrorAction SilentlyContinue)) {{ break }}
  Start-Sleep -Milliseconds 100
}}
$p = Start-Process -FilePath $installer -ArgumentList '/S' -PassThru
$p.WaitForExit()
if (Test-Path -LiteralPath $targetExe) {{
  Start-Process -FilePath $targetExe
}}
Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
"#,
                pid = pid,
                target = target_exe.to_string_lossy().replace('\'', "''"),
                installer = installer_exe.to_string_lossy().replace('\'', "''"),
                work_dir = work_dir.to_string_lossy().replace('\'', "''"),
            );
            (work_dir, script)
        }
    };

    let script_path = work_dir.join("apply-update.ps1");
    // Windows PowerShell reads scripts as ANSI unless they start with a UTF-8 mark, which breaks
    // paths under user names with accents.
    fs::write(&script_path, format!("\u{feff}{script_content}")).map_err(|e| e.to_string())?;

    hidden_command("powershell.exe")
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            &script_path.to_string_lossy(),
        ])
        .spawn()
        .map_err(|e| format!("Failed to start update script: {e}"))?;

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_semver_and_prefers_desktop_exe() {
        assert_eq!(
            SemVer::parse("v0.3.0"),
            Some(SemVer {
                major: 0,
                minor: 3,
                patch: 0
            })
        );
        assert_eq!(
            SemVer::parse("windows-v0.4.2"),
            Some(SemVer {
                major: 0,
                minor: 4,
                patch: 2
            })
        );

        let mac_only = GitHubRelease {
            tag_name: "macos-v0.9.0".to_string(),
            body: None,
            draft: false,
            prerelease: false,
            html_url: "https://example.com/mac".to_string(),
            assets: vec![GitHubReleaseAsset {
                name: "gCosmos-macos.zip".to_string(),
                browser_download_url: "https://example.com/mac.zip".to_string(),
                size: 1000,
            }],
        };

        let win_release = GitHubRelease {
            tag_name: "v0.4.0".to_string(),
            body: Some("Release notes".to_string()),
            draft: false,
            prerelease: false,
            html_url: "https://example.com/v0.4.0".to_string(),
            assets: vec![
                GitHubReleaseAsset {
                    name: "gcosmos-probe.exe".to_string(),
                    browser_download_url: "https://example.com/probe.exe".to_string(),
                    size: 500,
                },
                GitHubReleaseAsset {
                    name: "gcosmos-desktop.exe".to_string(),
                    browser_download_url: "https://example.com/gcosmos-desktop.exe".to_string(),
                    size: 15_000_000,
                },
                GitHubReleaseAsset {
                    name: "gCosmos_0.4.0_x64-setup.exe".to_string(),
                    browser_download_url: "https://example.com/setup.exe".to_string(),
                    size: 18_000_000,
                },
            ],
        };

        let chosen = select_latest_windows_release(&[mac_only, win_release], "0.3.0")
            .expect("should select v0.4.0");
        assert_eq!(chosen.version, "0.4.0");
        assert_eq!(chosen.asset_name, "gcosmos-desktop.exe");
    }

    #[test]
    fn refuses_updates_from_other_places_or_with_path_names() {
        let release = |url: &str, name: &str| AvailableRelease {
            version: "9.0.0".to_string(),
            tag_name: "v9.0.0".to_string(),
            release_notes: String::new(),
            html_url: String::new(),
            asset_name: name.to_string(),
            download_url: url.to_string(),
            asset_size: 1,
        };
        let good = "https://github.com/stoicul/gCosmos/releases/download/v9.0.0/gcosmos-desktop.exe";
        assert!(validate_release_asset(&release(good, "gcosmos-desktop.exe")).is_ok());
        assert!(validate_release_asset(&release("https://example.com/a.exe", "a.exe")).is_err());
        assert!(validate_release_asset(&release(good, "..\\a.exe")).is_err());
        assert!(validate_release_asset(&release(good, "a/b.exe")).is_err());
    }
}
