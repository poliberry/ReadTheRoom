//! Discord Rich Presence over Discord's local IPC socket.
//!
//! The client lives on its own thread so a missing or slow Discord never blocks the UI.
//! If Discord isn't running, updates are kept and retried every few seconds, so presence
//! shows up as soon as Discord starts. Without a client ID (set DISCORD_CLIENT_ID when
//! building) everything here is a no-op.

use discord_rich_presence::{activity, DiscordIpc, DiscordIpcClient};
use serde::Deserialize;
use std::sync::mpsc::{channel, RecvTimeoutError, Sender};
use std::sync::Mutex;
use std::time::Duration;

const CLIENT_ID: Option<&str> = option_env!("DISCORD_CLIENT_ID");
const RETRY: Duration = Duration::from_secs(8);

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Presence {
    pub details: String,
    pub state: Option<String>,
    /// Unix seconds; shows "elapsed" in Discord.
    pub start: Option<i64>,
    /// [current, max]
    pub party: Option<[i32; 2]>,
    pub large_image: Option<String>,
    pub large_text: Option<String>,
    pub small_image: Option<String>,
    pub small_text: Option<String>,
    pub button: Option<(String, String)>,
}

enum Msg {
    Set(Presence),
    Clear,
}

pub struct Discord(Mutex<Option<Sender<Msg>>>);

impl Discord {
    pub fn new() -> Self {
        let id = CLIENT_ID.map(str::trim).filter(|s| !s.is_empty());
        let Some(id) = id else { return Self(Mutex::new(None)) };
        let (tx, rx) = channel::<Msg>();
        let id = id.to_string();
        std::thread::Builder::new()
            .name("discord-rpc".into())
            .spawn(move || {
                let mut client: Option<DiscordIpcClient> = None;
                let mut wanted: Option<Presence> = None;
                let mut dirty = false;
                loop {
                    match rx.recv_timeout(RETRY) {
                        Ok(Msg::Set(p)) => {
                            wanted = Some(p);
                            dirty = true;
                        }
                        Ok(Msg::Clear) => {
                            wanted = None;
                            dirty = true;
                        }
                        Err(RecvTimeoutError::Timeout) => {}
                        Err(RecvTimeoutError::Disconnected) => break,
                    }
                    if !dirty {
                        continue;
                    }
                    if client.is_none() {
                        client = DiscordIpcClient::new(&id).ok().and_then(|mut c| c.connect().ok().map(|_| c));
                    }
                    let Some(c) = client.as_mut() else { continue }; // Discord not running: retry later
                    let ok = match &wanted {
                        Some(p) => c.set_activity(build(p)).is_ok(),
                        None => c.clear_activity().is_ok(),
                    };
                    if ok {
                        dirty = false;
                    } else {
                        // Discord was closed or restarted: reconnect on the next tick.
                        let _ = c.close();
                        client = None;
                    }
                }
                if let Some(mut c) = client {
                    let _ = c.clear_activity();
                    let _ = c.close();
                }
            })
            .ok();
        Self(Mutex::new(Some(tx)))
    }

    fn send(&self, msg: Msg) {
        if let Some(tx) = self.0.lock().unwrap().as_ref() {
            let _ = tx.send(msg);
        }
    }
}

fn build(p: &Presence) -> activity::Activity<'_> {
    let mut a = activity::Activity::new().details(&p.details);
    if let Some(s) = &p.state {
        a = a.state(s);
    }
    if let Some(start) = p.start {
        a = a.timestamps(activity::Timestamps::new().start(start));
    }
    if let Some([cur, max]) = p.party {
        a = a.party(activity::Party::new().size([cur, max]));
    }
    let mut assets = activity::Assets::new();
    if let Some(v) = &p.large_image {
        assets = assets.large_image(v);
    }
    if let Some(v) = &p.large_text {
        assets = assets.large_text(v);
    }
    if let Some(v) = &p.small_image {
        assets = assets.small_image(v);
    }
    if let Some(v) = &p.small_text {
        assets = assets.small_text(v);
    }
    a = a.assets(assets);
    if let Some((label, url)) = &p.button {
        a = a.buttons(vec![activity::Button::new(label, url)]);
    }
    a
}

#[tauri::command]
pub fn discord_available() -> bool {
    CLIENT_ID.map(str::trim).is_some_and(|s| !s.is_empty())
}

#[tauri::command]
pub fn discord_set(state: tauri::State<'_, Discord>, presence: Presence) {
    state.send(Msg::Set(presence));
}

#[tauri::command]
pub fn discord_clear(state: tauri::State<'_, Discord>) {
    state.send(Msg::Clear);
}
