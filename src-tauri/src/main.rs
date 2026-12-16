// Prevents additional console window on Windows in release, DO NOT REMOVE!!
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    #[cfg(target_os = "linux")]
    linux_renderer();
    rtr_lib::run()
}

/// On Hyprland, WebKitGTK's DMABUF renderer makes the window blink whenever something new appears over the
/// table. Shared-memory frames stop it and keep GPU rendering (disabling the renderer is far slower).
/// A value the player sets themselves is kept.
#[cfg(target_os = "linux")]
fn linux_renderer() {
    let var = |k: &str| std::env::var(k).unwrap_or_default();
    let hyprland = !var("HYPRLAND_INSTANCE_SIGNATURE").is_empty() || var("XDG_CURRENT_DESKTOP").to_lowercase().contains("hyprland");
    if hyprland && std::env::var_os("WEBKIT_DMABUF_RENDERER_FORCE_SHM").is_none() {
        // SAFETY: first thing in main, before any other thread exists to read the environment
        unsafe { std::env::set_var("WEBKIT_DMABUF_RENDERER_FORCE_SHM", "1") };
    }
}
