// Read The Room is a web-tech game: all game logic lives in the React/three.js frontend
// and the Neon-hosted API. The Rust side hosts the window and a few desktop extras:
// auto-updates, Discord Rich Presence, and Linux webview audio settings.

#[cfg(desktop)]
mod discord;
#[cfg(desktop)]
mod migrate;
mod fonts;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let builder = tauri::Builder::default().plugin(tauri_plugin_opener::init());

    #[cfg(desktop)]
    let builder = builder
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .manage(discord::Discord::new())
        .invoke_handler(tauri::generate_handler![
            updates_enabled,
            discord::discord_available,
            discord::discord_set,
            discord::discord_clear,
            discord::discord_take_join,
            fonts::system_fonts,
            migrate::migrate_check,
            migrate::migrate_run
        ]);

    builder
        .setup(|app| {
            #[cfg(desktop)]
            {
                use tauri::Manager;
                app.state::<discord::Discord>().attach(app.handle().clone());
            }
            #[cfg(target_os = "linux")]
            linux_audio(app)?;
            #[cfg(not(target_os = "linux"))]
            let _ = app;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}

/// Whether this build can update itself: only builds made with a signing key carry the
/// updater's public key (CI adds it from the TAURI_UPDATER_PUBKEY repository variable).
#[cfg(desktop)]
#[tauri::command]
fn updates_enabled(app: tauri::AppHandle) -> bool {
    app.config()
        .plugins
        .0
        .get("updater")
        .and_then(|u| u.get("pubkey"))
        .and_then(|p| p.as_str())
        .is_some_and(|k| !k.trim().is_empty())
}

/// WebKitGTK: make sure WebAudio and media are on (some distro builds default them off)
/// and that audio may start without waiting for a media-element gesture.
#[cfg(target_os = "linux")]
fn linux_audio(app: &mut tauri::App) -> Result<(), Box<dyn std::error::Error>> {
    use tauri::Manager;
    use webkit2gtk::{SettingsExt, WebViewExt};
    if let Some(window) = app.get_webview_window("main") {
        window.with_webview(|wv| {
            if let Some(settings) = WebViewExt::settings(&wv.inner()) {
                settings.set_enable_webaudio(true);
                settings.set_enable_media(true);
                settings.set_media_playback_requires_user_gesture(false);
            }
        })?;
    }
    Ok(())
}
