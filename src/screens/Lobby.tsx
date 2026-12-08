import { useEffect, useState } from "react";
import { MIN_PLAYERS } from "../../shared/engine";
import type { GameSettings, PackSummary } from "../../shared/types";
import { act, useGame } from "../game/store";
import { api } from "../lib/api";
import { useAuth } from "../lib/auth";
import { BUNDLED_PACKS, bundledSummary } from "../lib/packs";
import { useUI } from "../lib/ui";
import { MenuBackdrop } from "../three/MenuBackdrop";
import { Avatar, Check, Seg, SettingRow, Stepper } from "../ui/common";
import { Icon } from "../ui/icons";
import { sfx } from "../ui/sound";
import { TopRight } from "./Home";

export function usePackChoices() {
  const signedIn = useAuth((s) => s.status === "signedIn");
  const [packs, setPacks] = useState<PackSummary[]>(BUNDLED_PACKS.map(bundledSummary));
  useEffect(() => {
    let alive = true;
    (async () => {
      try {
        const [pub, mine] = await Promise.all([api.listPacks("public"), signedIn ? api.listPacks("mine") : Promise.resolve([])]);
        const all = new Map<string, PackSummary>();
        for (const p of [...BUNDLED_PACKS.map(bundledSummary), ...pub, ...mine]) if (!all.has(p.id)) all.set(p.id, p);
        if (alive) setPacks([...all.values()]);
      } catch {
        /* offline: bundled only */
      }
    })();
    return () => {
      alive = false;
    };
  }, [signedIn]);
  return packs;
}

const secs = (v: number) => (v ? `${v}s` : "Off");

export function Lobby() {
  const { view, meId, room, ctl, connection } = useGame();
  const ui = useUI();
  const packs = usePackChoices();
  const [packFilter, setPackFilter] = useState("");
  if (!view || !ctl) return null;
  const isHost = view.hostId === meId;
  const s = view.settings;
  const online = ctl.mode === "online";
  const set = (patch: Partial<GameSettings>) => act((c) => c.updateSettings(patch));
  const togglePack = (id: string) => {
    if (!isHost) return;
    sfx.click();
    const on = s.packIds.includes(id);
    if (on && s.packIds.length === 1) return ui.showToast("You need at least one pack.");
    set({ packIds: on ? s.packIds.filter((p) => p !== id) : [...s.packIds, id] });
  };
  const chosen = packs.filter((p) => s.packIds.includes(p.id));
  const responses = chosen.reduce((n, p) => n + p.responseCount, 0);
  const prompts = chosen.reduce((n, p) => n + p.promptCount, 0);
  const q = packFilter.toLowerCase();
  const shown = packs.filter((p) => !q || p.name.toLowerCase().includes(q) || s.packIds.includes(p.id));
  const canStart = view.players.length >= MIN_PLAYERS;
  const seats = Math.max(MIN_PLAYERS, Math.min(s.maxPlayers, view.players.length + 1));

  return (
    <div className="screen">
      <MenuBackdrop />
      <div className="topbar">
        <button className="icon-btn" title="Leave" onClick={() => (sfx.click(), act((c) => c.leave()))}>
          <Icon name="back" />
        </button>
        <div>
          <div className="eyebrow" style={{ color: "var(--muted-2)" }}>
            {online ? (room?.isPublic ? "Public room" : "Private room") : "Offline"}
          </div>
          <div className="h1" style={{ color: "var(--card)" }}>
            {online ? "Lobby" : "Play vs bots"}
          </div>
        </div>
        {online && room && (
          <button
            className="btn"
            style={{ marginLeft: 18, padding: "8px 10px 8px 16px", gap: 14 }}
            title="Copy room code"
            onClick={() => {
              navigator.clipboard?.writeText(room.code).catch(() => {});
              sfx.click();
              ui.showToast(`Room code ${room.code} copied`);
            }}
          >
            <span className="display" style={{ fontSize: 30, letterSpacing: "0.16em" }}>
              {room.code}
            </span>
            <span className="tag">
              <Icon name="copy" size={12} /> Copy
            </span>
          </button>
        )}
        {online && <span className={`tag ghost ${connection === "live" ? "live" : ""}`}>{connection === "live" ? "Live" : "Syncing"}</span>}
        <div className="grow" />
        <TopRight />
      </div>

      <div className="layer" style={{ flex: 1, minHeight: 0, display: "grid", gridTemplateColumns: "1.15fr 1fr", gap: 22, padding: "6px 28px 28px" }}>
        {/* ---------- players */}
        <div className="paper col" style={{ padding: 24, gap: 16, minHeight: 0, animation: "deal-in 0.45s var(--spring)" }}>
          <div className="row">
            <div className="grow">
              <div className="eyebrow">Room</div>
              <div className="h2">
                Players <span className="num muted">{view.players.length}/{s.maxPlayers}</span>
              </div>
            </div>
            {isHost && view.players.length < s.maxPlayers && (
              <button className="btn sm" onClick={() => (sfx.click(), act((c) => c.addBot()))}>
                <Icon name="bot" size={16} />
                Add bot
              </button>
            )}
          </div>
          <div className="grid scroll stagger" style={{ gridTemplateColumns: "repeat(auto-fill, minmax(150px, 1fr))", alignContent: "start", gap: 12, padding: "4px 2px 8px" }}>
            {view.players.map((p) => (
              <div key={p.id} className={`tile ${p.id === meId ? "sel" : "flat"}`} style={{ position: "relative", display: "flex", flexDirection: "column", alignItems: "center", gap: 10, padding: "20px 12px 14px", opacity: p.connected ? 1 : 0.5 }}>
                <Avatar index={p.avatar} name={p.name} size={64} bot={p.isBot} />
                <div style={{ fontWeight: 850, textAlign: "center", lineHeight: 1.15, maxWidth: "100%", overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{p.name}</div>
                <div className="row" style={{ gap: 5, minHeight: 20 }}>
                  {p.id === meId && <span className="tag">You</span>}
                  {p.id === view.hostId && (
                    <span className="tag mustard">
                      <Icon name="crown" size={11} strokeWidth={2.6} /> Host
                    </span>
                  )}
                  {p.isBot && <span className="tag outline">Bot</span>}
                  {!p.connected && <span className="tag outline">Away</span>}
                  {!p.isBot && p.id !== view.hostId && p.id !== meId && p.connected && <span className="tag outline">Ready</span>}
                </div>
                {isHost && p.id !== meId && (
                  <button className="icon-btn" style={{ position: "absolute", top: 6, right: 6, width: 30, height: 30, borderRadius: 8 }} title={p.isBot ? "Remove bot" : "Kick"} onClick={() => act((c) => c.kick(p.id))}>
                    <Icon name="close" size={14} />
                  </button>
                )}
              </div>
            ))}
            {Array.from({ length: Math.max(0, seats - view.players.length) }).map((_, i) => (
              <button
                key={`empty${i}`}
                className="tile flat"
                disabled={!isHost}
                onClick={() => isHost && (sfx.click(), act((c) => c.addBot()))}
                style={{ borderStyle: "dashed", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: 8, minHeight: 154, background: "transparent", cursor: isHost ? "pointer" : "default", color: "var(--muted)", fontWeight: 750 }}
              >
                <span style={{ width: 64, height: 64, borderRadius: "50%", border: "2px dashed rgba(22,19,15,0.25)", display: "grid", placeItems: "center" }}>
                  <Icon name={online ? "user" : "plus"} />
                </span>
                {online ? (isHost ? "Empty seat" : "Empty seat") : "Add bot"}
              </button>
            ))}
          </div>
          <div className="grow" />
          {isHost ? (
            <button className="btn primary xl block" disabled={!canStart} onClick={() => (sfx.deal(), act((c) => c.start()))}>
              {canStart ? (
                <>
                  Start game <Icon name="play" size={20} />
                </>
              ) : (
                `Need ${MIN_PLAYERS - view.players.length} more player${MIN_PLAYERS - view.players.length > 1 ? "s" : ""}`
              )}
            </button>
          ) : (
            <div className="tile flat row" style={{ justifyContent: "center", gap: 12, fontWeight: 800 }}>
              <span className="thinking" style={{ color: "var(--accent)" }}>
                <i />
                <i />
                <i />
              </span>
              Waiting for the host to start
            </div>
          )}
        </div>

        {/* ---------- rules + packs */}
        <div className="col" style={{ gap: 22, minHeight: 0 }}>
          <div className="paper" style={{ padding: "20px 24px 14px", animation: "deal-in 0.5s var(--spring) 0.05s backwards" }}>
            <div className="row" style={{ marginBottom: 4 }}>
              <div className="grow">
                <div className="eyebrow">Rules</div>
                <div className="h2">Settings</div>
              </div>
              {!isHost && (
                <span className="tag outline">
                  <Icon name="lock" size={11} /> Host only
                </span>
              )}
            </div>
            <SettingRow label="Points to win">
              <Stepper value={s.pointsToWin} min={1} max={20} onChange={(v) => set({ pointsToWin: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Cards in hand">
              <Stepper value={s.handSize} min={5} max={12} onChange={(v) => set({ handSize: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Time to play" hint="Off means no time limit">
              <Stepper value={s.submitSeconds} min={0} max={180} step={15} format={secs} onChange={(v) => set({ submitSeconds: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Time to judge">
              <Stepper value={s.judgeSeconds} min={0} max={180} step={15} format={secs} onChange={(v) => set({ judgeSeconds: v })} disabled={!isHost} />
            </SettingRow>
            {online && (
              <>
                <hr className="divider" />
                <SettingRow label="Seats">
                  <Stepper value={s.maxPlayers} min={3} max={12} onChange={(v) => set({ maxPlayers: v })} disabled={!isHost} />
                </SettingRow>
                {isHost && room && (
                  <>
                    <hr className="divider" />
                    <SettingRow label="Visibility">
                      <Seg
                        value={room.isPublic ? "public" : "private"}
                        onChange={(v) =>
                          act(async (c) => {
                            await c.updateSettings({ isPublic: v === "public" } as Partial<GameSettings>);
                            useGame.setState({ room: { ...room, isPublic: v === "public" } });
                          })
                        }
                        options={[
                          { value: "private", label: "Private" },
                          { value: "public", label: "Public" },
                        ]}
                      />
                    </SettingRow>
                  </>
                )}
              </>
            )}
          </div>

          <div className="paper col" style={{ padding: "20px 24px", gap: 12, flex: 1, minHeight: 0, animation: "deal-in 0.55s var(--spring) 0.1s backwards" }}>
            <div className="row">
              <div className="grow">
                <div className="eyebrow">Cards</div>
                <div className="h2">Packs</div>
              </div>
              <div style={{ textAlign: "right", fontSize: 12, fontWeight: 750, lineHeight: 1.3 }} className="muted num">
                {prompts} prompts
                <br />
                {responses} answers
              </div>
            </div>
            <div style={{ position: "relative" }}>
              <span style={{ position: "absolute", left: 12, top: 11, color: "var(--muted)" }}>
                <Icon name="search" size={18} />
              </span>
              <input placeholder="Search packs" value={packFilter} onChange={(e) => setPackFilter(e.target.value)} style={{ width: "100%", paddingLeft: 38 }} />
            </div>
            <div className="col scroll" style={{ gap: 8, paddingRight: 4, margin: "0 -4px", padding: "2px 4px" }}>
              {shown.map((p) => {
                const on = s.packIds.includes(p.id);
                return (
                  <div key={p.id} className={`tile ${on ? "sel" : "flat"} ${isHost ? "click" : ""}`} style={{ padding: "10px 12px", display: "flex", alignItems: "center", gap: 12 }} onClick={() => togglePack(p.id)}>
                    <Check on={on} />
                    <div className="grow" style={{ minWidth: 0 }}>
                      <div style={{ fontWeight: 850, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{p.name}</div>
                      <div className="muted num" style={{ fontSize: 12, fontWeight: 650 }}>
                        {p.promptCount} prompts · {p.responseCount} answers{p.ownerName ? ` · ${p.ownerName}` : ""}
                      </div>
                    </div>
                    {p.isOfficial ? <span className="tag accent">Official</span> : <span className="tag outline">Community</span>}
                  </div>
                );
              })}
              {shown.length === 0 && <div className="muted" style={{ padding: 12, fontWeight: 650 }}>No packs match “{packFilter}”.</div>}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
