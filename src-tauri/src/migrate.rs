// The move to the new desktop app.
//
// The game's desktop app is now built with Godot and released under "vX.Y.Z-stable" tags. This,
// the old app's last release, swaps itself out for it: it finds the newest "-stable" release,
// downloads this computer's build from the godot.json listed there, checks it against the same
// signing key the old updater trusted, hands the player's sign-in and settings over through a
// file the new app reads on its first launch (godot/core/tauri_import.gd), puts the new app
// where this one is installed (so shortcuts, the Start menu and the Dock keep working) and
// starts it.

use serde::{Deserialize, Serialize};
use std::io::Write;
use std::path::{Path, PathBuf};
use tauri::{AppHandle, Emitter};

const RELEASES: &str = "https://api.github.com/repos/poliberry/ReadTheRoom/releases?per_page=30";
const USER_AGENT: &str = "ReadTheRoom-Migrator";

/// What the new app's download looks like, for the screen to show before it starts.
#[derive(Serialize, Clone)]
pub struct Plan {
    version: String,
    size: u64,
}

#[derive(Serialize, Clone)]
struct Progress {
    /// "download" | "check" | "install"
    phase: &'static str,
    done: u64,
    total: u64,
}

#[derive(Deserialize)]
struct Release {
    tag_name: String,
    draft: bool,
    prerelease: bool,
    assets: Vec<Asset>,
}

#[derive(Deserialize)]
struct Asset {
    name: String,
    browser_download_url: String,
}

#[derive(Deserialize)]
struct Manifest {
    version: String,
    platforms: std::collections::HashMap<String, Build>,
}

#[derive(Deserialize, Clone)]
struct Build {
    url: String,
    size: u64,
    sha256: String,
    signature: Option<String>,
}

/// This computer's entry in godot.json.
fn platform_key() -> Option<&'static str> {
    if cfg!(target_os = "macos") {
        Some("macos-universal")
    } else if cfg!(all(windows, target_arch = "x86_64")) {
        Some("windows-x86_64")
    } else if cfg!(all(target_os = "linux", target_arch = "x86_64")) {
        Some("linux-x86_64")
    } else {
        None
    }
}

fn pubkey(app: &AppHandle) -> Option<String> {
    app.config()
        .plugins
        .0
        .get("updater")
        .and_then(|u| u.get("pubkey"))
        .and_then(|p| p.as_str())
        .map(|k| k.trim().to_string())
        .filter(|k| !k.is_empty())
}

/// "v1.2.3-stable" -> [1, 2, 3]
fn stable_version(tag: &str) -> Option<[u64; 3]> {
    let v = tag.strip_prefix('v')?.strip_suffix("-stable")?;
    let mut parts = v.split('.').map(|p| p.parse::<u64>().ok());
    let out = [parts.next()??, parts.next()??, parts.next()??];
    parts.next().is_none().then_some(out)
}

fn client() -> Result<reqwest::Client, String> {
    if rustls::crypto::CryptoProvider::get_default().is_none() {
        #[allow(deprecated)] // the same provider the updater plugin installs
        let _ = rustls::crypto::ring::default_provider().install_default();
    }
    reqwest::Client::builder()
        .user_agent(USER_AGENT)
        .build()
        .map_err(|e| e.to_string())
}

const OFFLINE: &str = "Couldn't reach GitHub to download the new app. Are you online?";

async fn get_json<T: for<'de> Deserialize<'de>>(http: &reqwest::Client, url: &str) -> Result<T, String> {
    let res = http
        .get(url)
        .header("Accept", "application/vnd.github+json")
        .send()
        .await
        .map_err(|_| OFFLINE.to_string())?;
    if !res.status().is_success() {
        return Err(format!("GitHub answered {} while looking for the new app.", res.status()));
    }
    let bytes = res.bytes().await.map_err(|_| OFFLINE.to_string())?;
    serde_json::from_slice(&bytes).map_err(|_| "The new app's release looks broken.".to_string())
}

/// The newest "-stable" release's build for this computer.
async fn find(http: &reqwest::Client) -> Result<(String, Build), String> {
    let key = platform_key().ok_or("The new app isn't made for this kind of computer.")?;
    // RTR_MIGRATE_FEED: a test stand-in for the GitHub releases list.
    let feed = std::env::var("RTR_MIGRATE_FEED").unwrap_or_else(|_| RELEASES.to_string());
    let releases: Vec<Release> = get_json(http, &feed).await?;
    let newest = releases
        .into_iter()
        .filter(|r| !r.draft && !r.prerelease)
        .filter_map(|r| stable_version(&r.tag_name).map(|v| (v, r)))
        .max_by_key(|(v, _)| *v)
        .map(|(_, r)| r)
        .ok_or("The new app hasn't been released yet. Try again later.")?;
    let manifest_url = newest
        .assets
        .iter()
        .find(|a| a.name == "godot.json")
        .map(|a| a.browser_download_url.clone())
        .ok_or("The new app's release is still being uploaded. Try again in a few minutes.")?;
    let manifest: Manifest = get_json(http, &manifest_url).await?;
    let build = manifest
        .platforms
        .get(key)
        .cloned()
        .ok_or("The new app isn't made for this kind of computer.")?;
    Ok((manifest.version, build))
}

/// Whether this build can move (CI builds carry the updater key), and what it would download.
#[tauri::command]
pub async fn migrate_check(app: AppHandle) -> Result<Option<Plan>, String> {
    if pubkey(&app).is_none() {
        return Ok(None); // dev or unsigned build: stay as we are
    }
    let (version, build) = find(&client()?).await?;
    Ok(Some(Plan { version, size: build.size }))
}

/// The new app's user data folder (Godot's custom user dir, "ReadTheRoom").
fn godot_user_dir() -> Option<PathBuf> {
    let base = if cfg!(windows) {
        std::env::var_os("APPDATA").map(PathBuf::from)
    } else if cfg!(target_os = "macos") {
        std::env::var_os("HOME").map(|h| PathBuf::from(h).join("Library/Application Support"))
    } else {
        std::env::var_os("XDG_DATA_HOME")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/share")))
    }?;
    Some(base.join("ReadTheRoom"))
}

/// What gets replaced: the .exe, the .app bundle, or the AppImage / binary.
fn install_target() -> Result<PathBuf, String> {
    let lost = || "Couldn't find where the game is installed.".to_string();
    if cfg!(target_os = "linux") {
        if let Some(appimage) = std::env::var_os("APPIMAGE").filter(|v| !v.is_empty()) {
            return Ok(PathBuf::from(appimage));
        }
    }
    let exe = std::env::current_exe().map_err(|_| lost())?;
    if cfg!(target_os = "macos") {
        // …/Read The Room.app/Contents/MacOS/read-the-room
        let bundle = exe.ancestors().nth(3).ok_or_else(lost)?;
        if bundle.extension().is_none_or(|e| e != "app") {
            return Err(lost());
        }
        if bundle.to_string_lossy().contains("/AppTranslocation/") {
            return Err("Move Read The Room to your Applications folder, open it from there, and try again.".into());
        }
        return Ok(bundle.to_path_buf());
    }
    Ok(exe)
}

/// The sign-in and settings, as the web app keeps them, for the new app's first launch.
#[derive(Deserialize, Serialize)]
pub struct Handoff {
    session: Option<String>,
    settings: Option<serde_json::Value>,
}

#[tauri::command]
pub async fn migrate_run(app: AppHandle, handoff: Handoff) -> Result<(), String> {
    let key = pubkey(&app).ok_or("This build can't install the new app.")?;
    let target = install_target()?;
    let user_dir = godot_user_dir().ok_or("Couldn't find a folder to save your settings in.")?;
    let work = user_dir.join("updates");
    std::fs::create_dir_all(&work).map_err(|e| format!("Couldn't make a download folder: {e}"))?;

    let http = client()?;
    let (_, build) = find(&http).await?;
    let file = work.join(if cfg!(windows) {
        "ReadTheRoom.exe"
    } else if cfg!(target_os = "macos") {
        "ReadTheRoom.zip"
    } else {
        "ReadTheRoom.x86_64"
    });
    let data = download(&app, &http, &build, &file).await?;

    let _ = app.emit("migrate-progress", Progress { phase: "check", done: 0, total: 0 });
    check(&data, &build, &key).inspect_err(|_| {
        let _ = std::fs::remove_file(&file);
    })?;
    drop(data);

    let _ = app.emit("migrate-progress", Progress { phase: "install", done: 0, total: 0 });
    let handoff = serde_json::to_vec(&handoff).map_err(|e| e.to_string())?;
    std::fs::write(user_dir.join("migrate.json"), handoff).map_err(|e| format!("Couldn't save your settings: {e}"))?;
    launch_installer(&file, &target, &work)?;
    app.exit(0);
    Ok(())
}

/// Streams the build to `file` with progress events; returns its bytes for the checks.
async fn download(app: &AppHandle, http: &reqwest::Client, build: &Build, file: &Path) -> Result<Vec<u8>, String> {
    let mut res = http.get(&build.url).send().await.map_err(|_| OFFLINE.to_string())?;
    if !res.status().is_success() {
        return Err(format!("GitHub answered {} to the download.", res.status()));
    }
    let total = res.content_length().unwrap_or(build.size);
    let mut out = std::fs::File::create(file).map_err(|e| format!("Couldn't save the download: {e}"))?;
    let mut data = Vec::with_capacity(total as usize);
    let mut last = std::time::Instant::now();
    while let Some(chunk) = res.chunk().await.map_err(|_| "The download stopped. Are you still online?".to_string())? {
        out.write_all(&chunk).map_err(|e| format!("Couldn't save the download: {e}"))?;
        data.extend_from_slice(&chunk);
        if last.elapsed().as_millis() > 100 {
            last = std::time::Instant::now();
            let _ = app.emit("migrate-progress", Progress { phase: "download", done: data.len() as u64, total });
        }
    }
    out.sync_all().map_err(|e| format!("Couldn't save the download: {e}"))?;
    let _ = app.emit("migrate-progress", Progress { phase: "download", done: data.len() as u64, total });
    Ok(data)
}

/// Size, SHA-256 and the updater key's signature: all three, or nothing gets installed.
fn check(data: &[u8], build: &Build, pubkey: &str) -> Result<(), String> {
    use base64::Engine;
    use sha2::Digest;
    let bad = || "The download didn't check out, so it wasn't installed. Try again.".to_string();
    if data.len() as u64 != build.size {
        return Err(bad());
    }
    let hash = sha2::Sha256::digest(data);
    let hex: String = hash.iter().map(|b| format!("{b:02x}")).collect();
    if !hex.eq_ignore_ascii_case(&build.sha256) {
        return Err(bad());
    }
    let b64 = base64::engine::general_purpose::STANDARD;
    let text = |s: &str| b64.decode(s.trim()).ok().and_then(|b| String::from_utf8(b).ok());
    let signature = build.signature.as_deref().and_then(text).ok_or_else(bad)?;
    let key = text(pubkey).ok_or_else(bad)?;
    let key = minisign_verify::PublicKey::decode(&key).map_err(|_| bad())?;
    let signature = minisign_verify::Signature::decode(&signature).map_err(|_| bad())?;
    key.verify(data, &signature, false).map_err(|_| bad())
}

fn sh(p: &Path) -> String {
    format!("'{}'", p.to_string_lossy().replace('\'', "'\\''"))
}

fn writable(dir: &Path) -> bool {
    let probe = dir.join(".rtr-write-test");
    let ok = std::fs::write(&probe, b"").is_ok();
    let _ = std::fs::remove_file(&probe);
    ok
}

/// Writes a small script that waits for this app to close, puts the new app in its place
/// (asking for an administrator when the install folder needs one) and starts it. The same
/// steps as the new app's own updater (godot/core/updater.gd), so both are tested the same way.
fn launch_installer(new_file: &Path, target: &Path, work: &Path) -> Result<(), String> {
    use std::process::Command;
    let pid = std::process::id();
    let parent = target.parent().ok_or("Couldn't find where the game is installed.")?;
    let elevate = !writable(parent);
    let prepare = |e: std::io::Error| format!("Couldn't prepare the new app: {e}");

    if cfg!(windows) {
        let (src, dst) = (new_file.display(), target.display());
        // Started elevated (an install in Program Files), "start" would run the game as admin
        // too, so it's started through Explorer, which runs it as the player.
        let run = if elevate { format!("explorer.exe \"{dst}\"") } else { format!("start \"\" \"{dst}\"") };
        let script = [
            "@echo off".to_string(),
            ":wait".to_string(),
            format!("tasklist /FI \"PID eq {pid}\" 2>NUL | find \"{pid}\" >NUL && (timeout /t 1 /nobreak >NUL & goto wait)"),
            format!("move /Y \"{src}\" \"{dst}\" >NUL || exit /b 1"),
            run,
            String::new(),
        ]
        .join("\r\n");
        let cmd = work.join("install.cmd");
        std::fs::write(&cmd, script).map_err(prepare)?;
        let mut c = if elevate {
            let mut c = Command::new("powershell.exe");
            c.args([
                "-NoProfile",
                "-WindowStyle",
                "Hidden",
                "-Command",
                &format!("Start-Process cmd.exe -ArgumentList '/c','\"{}\"' -Verb RunAs -WindowStyle Hidden", cmd.display()),
            ]);
            c
        } else {
            let mut c = Command::new("cmd.exe");
            c.arg("/c").arg(&cmd);
            c
        };
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            c.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
        }
        let mut child = c.spawn().map_err(prepare)?;
        if elevate {
            // PowerShell returns once the admin prompt is answered: refused, nothing moves.
            let ok = child.wait().map(|s| s.success()).unwrap_or(false);
            if !ok {
                return Err("The new app needs an administrator to install it.".into());
            }
        }
        return Ok(());
    }

    let script = if cfg!(target_os = "macos") {
        let unpacked = work.join("new");
        let swap_path = work.join("swap.sh");
        let swap = [
            "#!/bin/sh".to_string(),
            format!("APP=$(find {} -maxdepth 1 -name '*.app' | head -n 1)", sh(&unpacked)),
            "[ -n \"$APP\" ] || exit 1".to_string(),
            format!("rm -rf {t} && mv \"$APP\" {t}", t = sh(target)),
            String::new(),
        ]
        .join("\n");
        std::fs::write(&swap_path, swap).map_err(prepare)?;
        let run_swap = if elevate {
            format!(
                "osascript -e 'do shell script \"/bin/sh \\\"{}\\\"\" with administrator privileges'",
                swap_path.display()
            )
        } else {
            format!("/bin/sh {}", sh(&swap_path))
        };
        [
            "#!/bin/sh".to_string(),
            format!("while kill -0 {pid} 2>/dev/null; do sleep 0.5; done"),
            format!("rm -rf {u} && ditto -x -k {f} {u} || exit 1", u = sh(&unpacked), f = sh(new_file)),
            format!("{run_swap} || exit 1"),
            format!("xattr -dr com.apple.quarantine {} 2>/dev/null", sh(target)),
            format!("rm -rf {} {}", sh(&unpacked), sh(new_file)),
            format!("open {}", sh(target)),
            String::new(),
        ]
        .join("\n")
    } else {
        let swap = format!("mv -f {f} {t} && chmod 755 {t}", f = sh(new_file), t = sh(target));
        let swap = if elevate { format!("pkexec sh -c {}", sh(Path::new(&swap))) } else { swap };
        [
            "#!/bin/sh".to_string(),
            // out of the old AppImage's environment: its bundled libraries mustn't leak into the new app
            "unset LD_LIBRARY_PATH LD_PRELOAD APPDIR APPIMAGE ARGV0 OWD GST_PLUGIN_PATH GST_PLUGIN_SYSTEM_PATH GIO_MODULE_DIR GDK_PIXBUF_MODULE_FILE".to_string(),
            format!("while kill -0 {pid} 2>/dev/null; do sleep 0.5; done"),
            format!("{swap} || exit 1"),
            format!("{} >/dev/null 2>&1 &", sh(target)),
            String::new(),
        ]
        .join("\n")
    };
    let path = work.join("install.sh");
    std::fs::write(&path, script).map_err(prepare)?;
    Command::new("/bin/sh").arg(&path).spawn().map_err(prepare)?;
    Ok(())
}
