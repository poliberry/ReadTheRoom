//! The fonts installed on this computer, so players can use any of them in the game.
use std::collections::BTreeSet;
use std::sync::OnceLock;

static FAMILIES: OnceLock<Vec<String>> = OnceLock::new();

/// Font family names, sorted, without duplicates (each family once, whatever its styles).
fn families() -> &'static Vec<String> {
    FAMILIES.get_or_init(|| {
        let mut db = fontdb::Database::new();
        db.load_system_fonts();
        let mut names = BTreeSet::new();
        for face in db.faces() {
            // the first name is the English one where the font has several
            if let Some((name, _)) = face.families.first() {
                let name = name.trim();
                // names starting with "." are macOS's private system fonts
                if !name.is_empty() && !name.starts_with('.') && name.len() <= 100 {
                    names.insert(name.to_string());
                }
            }
        }
        let mut list: Vec<String> = names.into_iter().collect();
        list.sort_by_key(|n| n.to_lowercase());
        list
    })
}

#[tauri::command]
pub async fn system_fonts() -> Vec<String> {
    // reading every font file takes a moment the first time: keep it off the main thread
    tauri::async_runtime::spawn_blocking(|| families().clone()).await.unwrap_or_default()
}

#[cfg(test)]
mod tests {
    #[test]
    fn lists_fonts_sorted_without_duplicates() {
        let list = super::families();
        let mut sorted = list.clone();
        sorted.sort_by_key(|n| n.to_lowercase());
        sorted.dedup();
        assert_eq!(&sorted, list);
        assert!(list.iter().all(|n| !n.starts_with('.') && !n.trim().is_empty()));
    }
}
