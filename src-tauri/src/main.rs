// Prevents additional console window on Windows in release, DO NOT REMOVE!!
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    #[cfg(target_os = "linux")]
    linux_painting();
    rtr_lib::run()
}

/// WebKitGTK paints page content (menus, the hand, chat pop-ups) on the GPU with Skia, which
/// makes the whole window blink on some Linux setups (seen on Intel graphics under Wayland)
/// while the 3D table animates under those overlays. Paint page content on the CPU instead:
/// compositing and the WebGL table stay on the GPU, so play stays smooth. A player who sets
/// the variable themselves keeps their own value.
#[cfg(target_os = "linux")]
fn linux_painting() {
    if std::env::var_os("WEBKIT_SKIA_ENABLE_CPU_RENDERING").is_none() {
        // SAFETY: first thing in main, before any other thread exists to read the environment
        unsafe { std::env::set_var("WEBKIT_SKIA_ENABLE_CPU_RENDERING", "1") };
    }
}
