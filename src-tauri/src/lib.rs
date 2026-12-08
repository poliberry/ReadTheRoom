// Read The Room is a web-tech game: all logic lives in the React/three.js frontend
// and the Neon-hosted API. The Rust side only hosts the window.
#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
