//! Discord Rich Presence, and its "Join" button, over Discord's local IPC socket.
//!
//! The client lives on its own thread so a missing or slow Discord never blocks the UI.
//! If Discord isn't running, updates are kept and retried every few seconds, so presence
//! shows up as soon as Discord starts. A second thread reads what Discord sends back:
//! when a friend clicks "Join" on your profile, Discord tells their game the join secret
//! (the room code) and we pass it to the frontend as a `discord-join` event.
//! Without a client ID (set DISCORD_CLIENT_ID when building) everything here is a no-op.

use serde::Deserialize;
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{channel, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tauri::{AppHandle, Emitter};

const CLIENT_ID: Option<&str> = option_env!("DISCORD_CLIENT_ID");
const RETRY: Duration = Duration::from_secs(8);
/// How often to check for join requests in sync mode (Windows).
const POLL: Duration = Duration::from_secs(2);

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
    /// Online rooms: a party id and a join secret make Discord show a "Join" button.
    pub party_id: Option<String>,
    pub join_secret: Option<String>,
}

enum Msg {
    Set(Presence),
    Clear,
    /// The reader thread lost the connection.
    Lost,
}

pub struct Discord {
    tx: Mutex<Option<Sender<Msg>>>,
    app: Arc<Mutex<Option<AppHandle>>>,
}

// ---------------------------------------------------------------- transport
// Frames: little-endian u32 opcode, u32 length, then JSON. 0 = handshake, 1 = frame, 2 = close.

#[cfg(unix)]
type Pipe = std::os::unix::net::UnixStream;
#[cfg(windows)]
type Pipe = std::fs::File;

#[cfg(unix)]
fn open_pipe() -> Option<Pipe> {
    let base = ["XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"]
        .iter()
        .find_map(|k| std::env::var(k).ok())
        .unwrap_or_else(|| "/tmp".into());
    let subs = ["", "app/com.discordapp.Discord", "snap.discord-canary", "snap.discord", ".flatpak/com.discordapp.Discord/xdg-run"];
    for i in 0..10 {
        for sub in subs {
            let path = std::path::Path::new(&base).join(sub).join(format!("discord-ipc-{i}"));
            if let Ok(s) = Pipe::connect(&path) {
                return Some(s);
            }
        }
    }
    None
}

#[cfg(windows)]
fn open_pipe() -> Option<Pipe> {
    (0..10).find_map(|i| {
        std::fs::OpenOptions::new()
            .read(true)
            .write(true)
            .open(format!(r"\\?\pipe\discord-ipc-{i}"))
            .ok()
    })
}

fn write_frame(p: &mut Pipe, op: u32, data: &Value) -> std::io::Result<()> {
    let body = data.to_string();
    let mut buf = Vec::with_capacity(8 + body.len());
    buf.extend_from_slice(&op.to_le_bytes());
    buf.extend_from_slice(&(body.len() as u32).to_le_bytes());
    buf.extend_from_slice(body.as_bytes());
    p.write_all(&buf)?;
    p.flush()
}

fn read_frame(p: &mut Pipe) -> std::io::Result<(u32, Value)> {
    let mut head = [0u8; 8];
    p.read_exact(&mut head)?;
    let op = u32::from_le_bytes([head[0], head[1], head[2], head[3]]);
    let len = u32::from_le_bytes([head[4], head[5], head[6], head[7]]) as usize;
    if len > 1 << 20 {
        return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "frame too large"));
    }
    let mut body = vec![0u8; len];
    p.read_exact(&mut body)?;
    Ok((op, serde_json::from_slice(&body).unwrap_or(Value::Null)))
}

static NONCE: AtomicU64 = AtomicU64::new(1);
fn command(cmd: &str, args: Value, evt: Option<&str>) -> Value {
    let nonce = format!("rtr-{}", NONCE.fetch_add(1, Ordering::Relaxed));
    let mut v = json!({ "cmd": cmd, "args": args, "nonce": nonce });
    if let Some(e) = evt {
        v["evt"] = json!(e);
    }
    v
}

/// Windows named pipes opened for synchronous I/O serialize reads and writes: a read waiting on
/// another thread would hold up every write. There we read only right after our own commands
/// (Discord answers each one), and poll while a join secret is up. Elsewhere a reader thread
/// takes events as they come.
fn sync_reads() -> bool {
    cfg!(windows) || std::env::var_os("RTR_DISCORD_SYNC_READS").is_some()
}

type OnJoin = Arc<dyn Fn(String) + Send + Sync>;

/// A friend clicked "Join": Discord hands us the secret we published (the room code).
fn handle_event(v: &Value, on_join: &OnJoin) {
    let is_join = v.get("cmd").and_then(Value::as_str) == Some("DISPATCH") && v.get("evt").and_then(Value::as_str) == Some("ACTIVITY_JOIN");
    if is_join {
        if let Some(secret) = v.pointer("/data/secret").and_then(Value::as_str) {
            on_join(secret.to_string());
        }
    }
}

struct Conn {
    pipe: Pipe,
    on_join: OnJoin,
}

impl Conn {
    /// Send a command. In sync mode, also read until Discord's answer to it (handling any events first).
    fn call(&mut self, msg: Value) -> std::io::Result<()> {
        write_frame(&mut self.pipe, 1, &msg)?;
        if !sync_reads() {
            return Ok(());
        }
        let nonce = msg.get("nonce").cloned().unwrap_or(Value::Null);
        loop {
            let (op, v) = read_frame(&mut self.pipe)?;
            if op == 2 {
                return Err(std::io::Error::new(std::io::ErrorKind::ConnectionAborted, "closed"));
            }
            if op == 3 {
                // ping: answer with pong
                write_frame(&mut self.pipe, 4, &v)?;
                continue;
            }
            handle_event(&v, &self.on_join);
            if v.get("nonce") == Some(&nonce) {
                return Ok(());
            }
        }
    }
}

/// Connect, say hello, subscribe to join requests, and (outside sync mode) start the reader thread.
fn connect(id: &str, on_join: &OnJoin, tx: &Sender<Msg>) -> Option<Conn> {
    let mut pipe = open_pipe()?;
    write_frame(&mut pipe, 0, &json!({ "v": 1, "client_id": id })).ok()?;
    let (_, ready) = read_frame(&mut pipe).ok()?; // READY (or an error)
    if ready.get("evt").and_then(Value::as_str) != Some("READY") {
        return None;
    }
    if !sync_reads() {
        let mut reader = pipe.try_clone().ok()?;
        let mut ponger = pipe.try_clone().ok()?;
        let on_join = on_join.clone();
        let tx = tx.clone();
        std::thread::Builder::new()
            .name("discord-rpc-read".into())
            .spawn(move || loop {
                match read_frame(&mut reader) {
                    Ok((1, v)) => handle_event(&v, &on_join),
                    Ok((3, v)) => {
                        let _ = write_frame(&mut ponger, 4, &v);
                    }
                    Ok((2, _)) | Err(_) => {
                        let _ = tx.send(Msg::Lost);
                        break;
                    }
                    Ok(_) => {}
                }
            })
            .ok()?;
    }
    let mut conn = Conn { pipe, on_join: on_join.clone() };
    conn.call(command("SUBSCRIBE", json!({}), Some("ACTIVITY_JOIN"))).ok()?;
    Some(conn)
}

fn activity(p: &Presence) -> Value {
    let mut a = json!({ "details": p.details, "instance": false });
    if let Some(s) = &p.state {
        a["state"] = json!(s);
    }
    if let Some(start) = p.start {
        a["timestamps"] = json!({ "start": start });
    }
    let mut party = serde_json::Map::new();
    if let Some(id) = &p.party_id {
        party.insert("id".into(), json!(id));
        party.insert("privacy".into(), json!(1));
    }
    if let Some([cur, max]) = p.party {
        party.insert("size".into(), json!([cur, max]));
    }
    if !party.is_empty() {
        a["party"] = Value::Object(party);
    }
    let mut assets = serde_json::Map::new();
    for (k, v) in [("large_image", &p.large_image), ("large_text", &p.large_text), ("small_image", &p.small_image), ("small_text", &p.small_text)] {
        if let Some(v) = v {
            assets.insert(k.into(), json!(v));
        }
    }
    if !assets.is_empty() {
        a["assets"] = Value::Object(assets);
    }
    // Discord doesn't allow custom buttons together with a join secret.
    if let (Some(secret), Some(_)) = (&p.join_secret, &p.party_id) {
        a["secrets"] = json!({ "join": secret });
    } else if let Some((label, url)) = &p.button {
        a["buttons"] = json!([{ "label": label, "url": url }]);
    }
    a
}

/// The IPC thread: keep Discord showing what we were last asked to show.
fn run(id: &str, rx: std::sync::mpsc::Receiver<Msg>, tx: Sender<Msg>, on_join: OnJoin) {
    let mut conn: Option<Conn> = None;
    let mut wanted: Option<Presence> = None;
    let mut dirty = false;
    loop {
        let joinable = wanted.as_ref().is_some_and(|p| p.join_secret.is_some());
        let wait = if sync_reads() && joinable && conn.is_some() { POLL } else { RETRY };
        match rx.recv_timeout(wait) {
            Ok(Msg::Set(p)) => {
                wanted = Some(p);
                dirty = true;
            }
            Ok(Msg::Clear) => {
                wanted = None;
                dirty = true;
            }
            Ok(Msg::Lost) => {
                conn = None;
                dirty = true;
            }
            Err(RecvTimeoutError::Timeout) => {
                // sync mode: check for join requests now and then while someone could join
                if sync_reads() && joinable && !dirty {
                    if let Some(c) = conn.as_mut() {
                        if c.call(command("SUBSCRIBE", json!({}), Some("ACTIVITY_JOIN"))).is_err() {
                            conn = None;
                            dirty = true;
                        }
                    }
                }
            }
            Err(RecvTimeoutError::Disconnected) => break,
        }
        if !dirty {
            continue;
        }
        if conn.is_none() {
            conn = connect(id, &on_join, &tx);
        }
        let Some(c) = conn.as_mut() else { continue }; // Discord not running: retry later
        let act = wanted.as_ref().map(activity).unwrap_or(Value::Null);
        if c.call(command("SET_ACTIVITY", json!({ "pid": std::process::id(), "activity": act }), None)).is_ok() {
            dirty = false;
        } else {
            // Discord was closed or restarted: reconnect on the next tick.
            conn = None;
        }
    }
    if let Some(mut c) = conn {
        let _ = c.call(command("SET_ACTIVITY", json!({ "pid": std::process::id(), "activity": Value::Null }), None));
        let _ = write_frame(&mut c.pipe, 2, &json!({}));
    }
}

impl Discord {
    pub fn new() -> Self {
        let app: Arc<Mutex<Option<AppHandle>>> = Arc::new(Mutex::new(None));
        let id = CLIENT_ID.map(str::trim).filter(|s| !s.is_empty());
        let Some(id) = id else { return Self { tx: Mutex::new(None), app } };
        let (tx, rx) = channel::<Msg>();
        let shared = app.clone();
        let on_join: OnJoin = Arc::new(move |secret| {
            if let Some(app) = shared.lock().unwrap().as_ref() {
                let _ = app.emit("discord-join", secret);
            }
        });
        let id = id.to_string();
        let tx2 = tx.clone();
        std::thread::Builder::new().name("discord-rpc".into()).spawn(move || run(&id, rx, tx2, on_join)).ok();
        Self { tx: Mutex::new(Some(tx)), app }
    }

    /// Give the IPC threads the app handle, so join requests can reach the frontend.
    pub fn attach(&self, app: AppHandle) {
        *self.app.lock().unwrap() = Some(app);
    }

    fn send(&self, msg: Msg) {
        if let Some(tx) = self.tx.lock().unwrap().as_ref() {
            let _ = tx.send(msg);
        }
    }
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

#[cfg(all(test, unix))]
mod tests {
    use super::*;
    use std::os::unix::net::UnixListener;
    use std::sync::mpsc::channel;

    /// A stand-in for Discord: READY on handshake, an answer to every command, and a join
    /// request (sent unprompted) after the first SET_ACTIVITY.
    fn fake_discord(dir: &std::path::Path) -> std::thread::JoinHandle<Vec<Value>> {
        let listener = UnixListener::bind(dir.join("discord-ipc-0")).unwrap();
        std::thread::spawn(move || {
            let (mut s, _) = listener.accept().unwrap();
            let mut seen = vec![];
            let (op, _) = read_frame(&mut s).unwrap();
            assert_eq!(op, 0);
            write_frame(&mut s, 1, &json!({ "cmd": "DISPATCH", "evt": "READY", "data": {} })).unwrap();
            let mut sent_join = false;
            while let Ok((op, v)) = read_frame(&mut s) {
                if op != 1 {
                    break;
                }
                seen.push(v.clone());
                if !sent_join && v["cmd"] == "SET_ACTIVITY" {
                    write_frame(&mut s, 1, &json!({ "cmd": "DISPATCH", "evt": "ACTIVITY_JOIN", "data": { "secret": "ABCDE" } })).unwrap();
                    sent_join = true;
                }
                write_frame(&mut s, 1, &json!({ "cmd": v["cmd"], "nonce": v["nonce"], "data": {} })).unwrap();
                if seen.len() >= 3 {
                    break;
                }
            }
            seen
        })
    }

    fn presence() -> Presence {
        Presence {
            details: "Online · Round 2".into(),
            state: None,
            start: None,
            party: Some([3, 8]),
            large_image: None,
            large_text: None,
            small_image: None,
            small_text: None,
            button: Some(("Get the game".into(), "https://example.com".into())),
            party_id: Some("room-1".into()),
            join_secret: Some("ABCDE".into()),
        }
    }

    #[test]
    fn join_secrets_and_events_in_both_read_modes() {
        // the join secret replaces the button
        let a = activity(&presence());
        assert_eq!(a["secrets"]["join"], "ABCDE");
        assert_eq!(a["party"]["id"], "room-1");
        assert!(a.get("buttons").is_none());

        for sync in [false, true] {
            let dir = std::env::temp_dir().join(format!("rtr-discord-test-{}-{sync}", std::process::id()));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir).unwrap();
            unsafe {
                std::env::set_var("XDG_RUNTIME_DIR", &dir);
                if sync {
                    std::env::set_var("RTR_DISCORD_SYNC_READS", "1");
                } else {
                    std::env::remove_var("RTR_DISCORD_SYNC_READS");
                }
            }
            let server = fake_discord(&dir);
            let (jtx, jrx) = channel::<String>();
            let jtx = Mutex::new(jtx);
            let on_join: OnJoin = Arc::new(move |s| {
                let _ = jtx.lock().unwrap().send(s);
            });
            let (tx, _rx) = channel();
            let mut conn = connect("123", &on_join, &tx).expect("connects");
            conn.call(command("SET_ACTIVITY", json!({ "pid": 1, "activity": activity(&presence()) }), None)).unwrap();
            conn.call(command("SUBSCRIBE", json!({}), Some("ACTIVITY_JOIN"))).unwrap();
            assert_eq!(jrx.recv_timeout(Duration::from_secs(3)).unwrap(), "ABCDE", "sync={sync}");
            let seen = server.join().unwrap();
            assert_eq!(seen[0]["cmd"], "SUBSCRIBE");
            assert_eq!(seen[0]["evt"], "ACTIVITY_JOIN");
            assert_eq!(seen[1]["args"]["activity"]["secrets"]["join"], "ABCDE");
            let _ = std::fs::remove_dir_all(&dir);
        }
    }
}
