import { useEffect, useState } from "react";
import type { RoomInfo } from "../../shared/types";
import { enterOnlineRoom } from "../game/online";
import { api } from "../lib/api";
import { useAuth } from "../lib/auth";
import { errorMessage, useUI } from "../lib/ui";
import { MenuBackdrop } from "../three/MenuBackdrop";
import { Spinner } from "../ui/common";
import { Icon } from "../ui/icons";
import { sfx } from "../ui/sound";
import { PageHeader } from "./Packs";

export function Rooms() {
  const ui = useUI();
  const me = useAuth((s) => s.me);
  const [rooms, setRooms] = useState<RoomInfo[] | null>(null);
  const [busy, setBusy] = useState(false);

  const load = () =>
    api
      .listRooms()
      .then(setRooms)
      .catch((e) => {
        setRooms([]);
        ui.showToast(errorMessage(e));
      });

  useEffect(() => {
    load();
    const t = window.setInterval(load, 5000);
    return () => window.clearInterval(t);
  }, []);

  const go = async (fn: () => Promise<Parameters<typeof enterOnlineRoom>[0]>) => {
    if (busy || !me) return;
    sfx.click();
    setBusy(true);
    try {
      enterOnlineRoom(await fn(), me.id);
    } catch (e) {
      ui.showToast(errorMessage(e));
      setBusy(false);
    }
  };

  return (
    <div className="screen">
      <MenuBackdrop />
      <PageHeader eyebrow="Online" title="Open rooms" onBack={() => ui.go("home")}>
        {rooms && <span className="tag ghost live" style={{ marginLeft: 14, padding: "6px 9px" }}>{rooms.length} open</span>}
      </PageHeader>
      <div className="row layer" style={{ padding: "0 28px 16px" }}>
        <span style={{ color: "var(--muted-2)", fontWeight: 650, fontSize: 14 }}>Public games you can join.</span>
        <div className="grow" />
        <button className="icon-btn" title="Refresh" onClick={() => (sfx.click(), load())}>
          <Icon name="refresh" />
        </button>
        <button className="btn primary" disabled={busy} onClick={() => go(() => api.quickMatch())}>
          <Icon name="bolt" size={18} />
          Quick match
        </button>
      </div>
      <div className="page-body">
        {!rooms ? (
          <div className="empty">
            <Spinner />
          </div>
        ) : rooms.length === 0 ? (
          <div className="empty">
            <Icon name="users" size={48} strokeWidth={1.5} />
            <div className="h2">No open rooms</div>
            <div>Try Quick match to start one.</div>
          </div>
        ) : (
          <div className="grid stagger" style={{ gridTemplateColumns: "repeat(auto-fill, minmax(320px, 1fr))", gap: 18 }}>
            {rooms.map((r) => {
              const full = r.playerCount >= r.maxPlayers;
              return (
                <div key={r.id} className={`tile room-tile ${full ? "" : "click"}`} style={{ opacity: full ? 0.6 : 1 }} onMouseEnter={sfx.hover} onClick={() => !full && go(() => api.joinRoomById(r.id))}>
                  <div className="row">
                    <div className="grow">
                      <div className="h2" style={{ fontSize: 21 }}>
                        {r.hostName}'s room
                      </div>
                      <div className="eyebrow" style={{ marginTop: 3, letterSpacing: "0.2em" }}>
                        {r.code}
                      </div>
                    </div>
                    {r.status === "lobby" ? <span className="tag mustard">In lobby</span> : <span className="tag accent">Playing</span>}
                  </div>
                  <div className="muted" style={{ fontSize: 13, fontWeight: 650, minHeight: 18 }}>
                    {r.packNames.join(" · ")}
                  </div>
                  <div className="row">
                    <div className="row" style={{ gap: 4 }}>
                      {Array.from({ length: r.maxPlayers }, (_, i) => (
                        <span key={i} style={{ width: 14, height: 18, borderRadius: 3, border: "2px solid var(--ink)", background: i < r.playerCount ? "var(--ink)" : "transparent" }} />
                      ))}
                    </div>
                    <span className="num" style={{ fontWeight: 850, fontSize: 14 }}>
                      {r.playerCount}/{r.maxPlayers}
                    </span>
                    <div className="grow" />
                    <span className="row" style={{ gap: 4, fontWeight: 850, fontSize: 13, textTransform: "uppercase", letterSpacing: "0.06em" }}>
                      {full ? "Full" : "Join"} {!full && <Icon name="chevron" size={16} />}
                    </span>
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );
}
