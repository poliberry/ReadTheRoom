import { useEffect, useState } from "react";
import { MIN_PLAYERS } from "../../shared/engine";
import type { GameSettings, PackSummary } from "../../shared/types";
import { act, useGame } from "../game/store";
import { api, cachedPacks, joinLink, watchLink } from "../lib/api";
import { useAuth } from "../lib/auth";
import { BUNDLED, isNsfw } from "../lib/packs";
import { useUI } from "../lib/ui";
import { BackdropSlot } from "../ui/Backdrop";
import { Avatar, Check, Seg, SettingRow, Stepper, Switch } from "../ui/common";
import { Icon } from "../ui/icons";
import { sfx } from "../ui/sound";
import { TopRight } from "./Home";
import { CardPointsButton, WriteCardModal } from "../ui/WriteCard";
import { ChatDock } from "../ui/TableExtras";
import { ConnDot } from "../ui/ConnDot";
import { RoomMusicSetting } from "../ui/RoomMusic";

export function usePackChoices() {
  const signedIn = useAuth((s) => s.status === "signedIn");
  const merge = (pub: PackSummary[], mine: PackSummary[]) => {
    const all = new Map<string, PackSummary>();
    for (const p of [...BUNDLED, ...pub, ...mine]) if (!all.has(p.id)) all.set(p.id, p);
    return [...all.values()];
  };
  const [packs, setPacks] = useState<PackSummary[]>(() => merge(cachedPacks("public") ?? [], signedIn ? cachedPacks("mine") ?? [] : []));
  useEffect(() => {
    let alive = true;
    (async () => {
      try {
        const [pub, mine] = await Promise.all([api.listPacks("public"), signedIn ? api.listPacks("mine") : Promise.resolve([])]);
        if (alive) setPacks(merge(pub, mine));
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
  const [writing, setWriting] = useState(false);
  if (!view || !ctl) return null;
  const isHost = view.hostId === meId;
  const s = view.settings;
  const online = ctl.mode === "online";
  const set = (patch: Partial<GameSettings>) => act((c) => c.updateSettings(patch));
  const myId = useAuth((a) => a.me?.id);
  const shared = new Map(view.sharedPacks.map((p) => [p.id, p]));
  const all = new Map<string, PackSummary>(packs.map((p) => [p.id, p]));
  for (const sp of view.sharedPacks)
    if (!all.has(sp.id))
      all.set(sp.id, { ...sp, description: "", ownerId: sp.sharedBy, ownerName: sp.sharedByName, isOfficial: false, playCount: 0, updatedAt: "" });
  const list = [...all.values()];
  const mine = (p: PackSummary) => !!myId && p.ownerId === myId;
  const togglePack = (p: PackSummary) => {
    const on = s.packIds.includes(p.id);
    const sp = shared.get(p.id);
    if (mine(p) && online && (!on || sp?.sharedBy === meId)) {
      if (on) return act((c) => c.unsharePack(p.id));
      return act((c) => c.sharePack(p));
    }
    if (!isHost) return mine(p) ? undefined : ui.showToast("Only the host can switch packs. Bring your own from the Your packs list.");
    if (on && s.packIds.length === 1) return ui.showToast("You need at least one pack.");
    if (sp && on) return act((c) => c.unsharePack(p.id));
    set({ packIds: on ? s.packIds.filter((x) => x !== p.id) : [...s.packIds, p.id] });
  };
  const chosen = list.filter((p) => s.packIds.includes(p.id));
  const responses = chosen.reduce((n, p) => n + p.responseCount, 0);
  const prompts = chosen.reduce((n, p) => n + p.promptCount, 0);
  const q = packFilter.toLowerCase();
  const rank = (p: PackSummary) => (s.packIds.includes(p.id) ? 0 : mine(p) ? 1 : 2);
  const shown = list.filter((p) => !q || p.name.toLowerCase().includes(q) || s.packIds.includes(p.id)).sort((a, b) => rank(a) - rank(b));
  const temp = s.mode === "temperature";
  // Room Temperature: bots take any empty seats when the game starts
  const canStart = temp || view.players.length >= MIN_PLAYERS;
  const seats = Math.max(MIN_PLAYERS, Math.min(s.maxPlayers, view.players.length + 1));

  return (
    <div className="screen">
      <BackdropSlot />
      <div className="topbar">
        <button className="icon-btn" title="Leave" onClick={() => (act((c) => c.leave()))}>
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
        {online && (
          <ConnDot state={connection} />
        )}
        {online && room && (
          <button
            className="btn sm"
            style={{ marginLeft: 8 }}
            title="A link that opens the game in a browser and joins this room. Works for friends without the app."
            onClick={() => {
              navigator.clipboard?.writeText(joinLink(room.code)).catch(() => {});
              ui.showToast("Invite link copied. Paste it anywhere: it opens the game and joins this room.");
            }}
          >
            <Icon name="send" size={15} /> Invite link
          </button>
        )}
        {online && room && (
          <button
            className="btn sm"
            style={{ marginLeft: 8 }}
            title="Anyone with this link can watch from their phone and vote for their favourite answers. They can also type the room code at play.wildmouth.games"
            onClick={() => {
              navigator.clipboard?.writeText(watchLink(room.code)).catch(() => {});
              ui.showToast("Audience link copied. Anyone with it can watch and vote from their phone.");
            }}
          >
            <Icon name="eye" size={15} /> Audience link
            {view.audience > 0 && <span className="tag num">{view.audience}</span>}
          </button>
        )}
        {online && <ChatDock view={view} meId={meId} placement="lobby" />}
        <div className="grow" />
        <TopRight />
      </div>

      <div className="layer lobby-grid" style={{ flex: 1, minHeight: 0, display: "grid", gridTemplateColumns: "1.15fr 1fr", gap: 22, padding: "6px 28px 28px" }}>
        <div className="paper col" style={{ padding: 24, gap: 16, minHeight: 0, animation: "deal-in 0.45s var(--spring)" }}>
          <div className="row">
            <div className="grow">
              <div className="eyebrow">{temp ? "Room Temperature" : "Room"}</div>
              <div className="h2">
                Players <span className="num muted">{view.players.length}/{s.maxPlayers}</span>
              </div>
            </div>
            {isHost && view.players.length < s.maxPlayers && (
              <button className="btn sm" onClick={() => (act((c) => c.addBot()))}>
                <Icon name="bot" size={16} />
                Add bot
              </button>
            )}
          </div>
          <div className="grid scroll stagger" style={{ gridTemplateColumns: "repeat(auto-fill, minmax(150px, 1fr))", alignContent: "start", gap: 12, padding: "4px 2px 8px" }}>
            {view.players.map((p) => (
              <div key={p.id} className={`tile ${p.id === meId ? "sel" : "flat"}`} style={{ position: "relative", display: "flex", flexDirection: "column", alignItems: "center", gap: 10, padding: "20px 12px 14px", opacity: p.connected ? 1 : 0.5 }}>
                <Avatar index={p.avatar} name={p.name} photo={p.photo} size={64} bot={p.isBot} />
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
                onClick={() => isHost && (act((c) => c.addBot()))}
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
            <button data-sfx="none" className="btn primary xl block" disabled={!canStart} onClick={() => (sfx.deal(), act((c) => c.start()))}>
              {canStart ? (
                <>
                  {temp && view.players.length < MIN_PLAYERS ? `Start with ${MIN_PLAYERS - view.players.length} bot${MIN_PLAYERS - view.players.length > 1 ? "s" : ""}` : "Start game"} <Icon name="play" size={20} />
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

        <div className="col scroll lobby-side" style={{ gap: 22, minHeight: 0, margin: "-4px -8px -8px", padding: "4px 8px 8px" }}>
          <div className="paper lobby-rules" style={{ padding: "20px 24px 14px", flex: "none", animation: "deal-in 0.5s var(--spring) 0.05s backwards" }}>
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
            {temp && (
              <ol className="temp-rules">
                <li>
                  <b>Pitch.</b> The spotlight puts a prompt with a card from their hand.
                </li>
                <li>
                  <b>Predict.</b> Everyone secretly guesses how the room will take it: laugh, groan, gasp or silence.
                </li>
                <li>
                  <b>React.</b> Eight seconds to tap your honest reaction.
                </li>
                <li>
                  <b>Read.</b> Up to 3 points for matching the room, double for the spotlight. Read everyone right for a Card Point.
                </li>
              </ol>
            )}
            <SettingRow label="Points to win">
              <Stepper value={s.pointsToWin} min={1} max={20} onChange={(v) => set({ pointsToWin: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Cards in hand">
              <Stepper value={s.handSize} min={5} max={12} onChange={(v) => set({ handSize: v })} disabled={!isHost} />
            </SettingRow>
            {!temp && (
              <>
            <hr className="divider" />
            <SettingRow label="Time to play" hint="Off means no time limit">
              <Stepper value={s.submitSeconds} min={0} max={180} step={15} format={secs} onChange={(v) => set({ submitSeconds: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Judge picks the prompt" hint="The judge chooses one of three prompt cards each round">
              <Switch on={s.choosePrompt !== false} onChange={(v) => set({ choosePrompt: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Smarter bots" hint="Bots ask an AI which cards are funniest, and chat. Off: they play at random">
              <Switch on={s.smartBots !== false} onChange={(v) => set({ smartBots: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Time to judge">
              <Stepper value={s.judgeSeconds} min={0} max={180} step={15} format={secs} onChange={(v) => set({ judgeSeconds: v })} disabled={!isHost} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Chaos" hint="Perks to draft and table events. Some: an event every few rounds. Lots: more events, and more ways to earn perks">
              <Seg
                value={s.chaos ?? "off"}
                onChange={(v) => isHost && set({ chaos: v as GameSettings["chaos"] })} // "off" clears it (undefined wouldn't survive JSON)
                options={[
                  { value: "off", label: "Off" },
                  { value: "some", label: "Some" },
                  { value: "lots", label: "Lots" },
                ]}
              />
            </SettingRow>
              </>
            )}
            {online && (
              <>
                <hr className="divider" />
                <SettingRow label="Seats">
                  <Stepper value={s.maxPlayers} min={3} max={12} onChange={(v) => set({ maxPlayers: v })} disabled={!isHost} />
                </SettingRow>
                {room?.isPublic && (
                  <>
                    <hr className="divider" />
                    <SettingRow label="18+ packs" hint="Public rooms leave 18+ packs out unless this is on">
                      <Switch on={!!s.allowNsfw} onChange={(v) => set({ allowNsfw: v })} disabled={!isHost} />
                    </SettingRow>
                  </>
                )}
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
                {room && (
                  <>
                    <hr className="divider" />
                    <RoomMusicSetting isHost={isHost} isPublic={room.isPublic} />
                  </>
                )}
              </>
            )}
          </div>

          <div className="paper col" style={{ padding: "20px 24px", gap: 12, flex: "1 0 auto", animation: "deal-in 0.55s var(--spring) 0.1s backwards" }}>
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
            <div className="row tile flat" style={{ padding: "8px 10px 8px 12px", gap: 10 }}>
              <div className="grow" style={{ fontSize: 13, fontWeight: 750 }}>
                {view.customCards.length ? `${view.customCards.length} custom card${view.customCards.length === 1 ? "" : "s"} in this room` : "No custom cards yet"}
              </div>
              <CardPointsButton onClick={() => setWriting(true)} />
            </div>
            {online && myId && (
              <div className="muted" style={{ fontSize: 12.5, fontWeight: 650, marginTop: -4 }}>
                Tap one of your packs to bring it into this game. Private ones too: everyone plays with it, nobody else can edit it.
              </div>
            )}
            <div style={{ position: "relative" }}>
              <span style={{ position: "absolute", left: 12, top: 11, color: "var(--muted)" }}>
                <Icon name="search" size={18} />
              </span>
              <input placeholder="Search packs" value={packFilter} onChange={(e) => setPackFilter(e.target.value)} style={{ width: "100%", paddingLeft: 38 }} />
            </div>
            <div className="col" style={{ gap: 8, margin: "0 -4px", padding: "2px 4px" }}>
              {shown.map((p) => {
                const on = s.packIds.includes(p.id);
                const sp = shared.get(p.id);
                const clickable = isHost || (online && mine(p));
                return (
                  <div key={p.id} className={`tile ${on ? "sel" : "flat"} ${clickable ? "click" : ""}`} style={{ padding: "10px 12px", display: "flex", alignItems: "center", gap: 12 }} onClick={() => togglePack(p)}>
                    <Check on={on} />
                    <div className="grow" style={{ minWidth: 0 }}>
                      <div style={{ fontWeight: 850, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{p.name}</div>
                      <div className="muted num" style={{ fontSize: 12, fontWeight: 650 }}>
                        {p.promptCount} prompts · {p.responseCount} answers
                        {sp ? ` · shared by ${sp.sharedBy === meId ? "you" : sp.sharedByName}` : p.ownerName && !mine(p) ? ` · ${p.ownerName}` : ""}
                      </div>
                    </div>
                    {isNsfw(p) && <span className="tag nsfw">18+</span>}
                    {p.isOfficial ? (
                      <span className="tag accent">Official</span>
                    ) : mine(p) ? (
                      <span className="tag mustard">{p.isPublic ? "Yours" : "Yours · private"}</span>
                    ) : sp && !sp.isPublic ? (
                      <span className="tag outline">Private</span>
                    ) : (
                      <span className="tag outline">Community</span>
                    )}
                  </div>
                );
              })}
              {shown.length === 0 && <div className="muted" style={{ padding: 12, fontWeight: 650 }}>No packs match “{packFilter}”.</div>}
            </div>
          </div>
        </div>
      </div>
      {writing && <WriteCardModal onClose={() => setWriting(false)} />}

    </div>
  );
}
