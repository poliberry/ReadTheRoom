import { ReportModal } from "../ui/TableExtras";
import { useEffect, useState } from "react";
import type { PackData, PackSummary } from "../../shared/types";
import { api, cachedPacks } from "../lib/api";
import { useAuth } from "../lib/auth";
import { BUNDLED, isNsfw, loadPacks } from "../lib/packs";
import { errorMessage, useUI } from "../lib/ui";
import { BackdropSlot } from "../ui/Backdrop";
import { Modal, Spinner } from "../ui/common";
import { Icon } from "../ui/icons";
import { TopRight } from "./Home";

export function PageHeader({ eyebrow, title, onBack, children }: { eyebrow: string; title: string; onBack: () => void; children?: React.ReactNode }) {
  return (
    <div className="topbar">
      <button className="icon-btn" title="Back" onClick={() => (onBack())}>
        <Icon name="back" />
      </button>
      <div className="page-title">
        <div className="eyebrow">{eyebrow}</div>
        <div className="h1">{title}</div>
      </div>
      {children}
      <div className="grow" />
      <TopRight />
    </div>
  );
}

export function Packs() {
  const ui = useUI();
  const signedIn = useAuth((s) => s.status === "signedIn");
  const [tab, setTab] = useState<"browse" | "mine">("browse");
  const [q, setQ] = useState("");
  const scope = tab === "mine" ? "mine" : "public";
  const [packs, setPacks] = useState<PackSummary[] | null>(() => cachedPacks("public") ?? null);
  const [preview, setPreview] = useState<PackSummary | null>(null);

  useEffect(() => {
    let alive = true;
    // show the last result for this tab and search at once, then refresh it
    setPacks(cachedPacks(scope, q) ?? null);
    // only wait for the user to stop typing; opening the screen or switching tabs fetches right away
    const typing = q !== "";
    const t = window.setTimeout(async () => {
      try {
        const list = await api.listPacks(scope, q);
        if (alive) setPacks(list);
      } catch (e) {
        if (!alive) return;
        if (tab === "browse") setPacks(BUNDLED.filter((p) => p.name.toLowerCase().includes(q.toLowerCase())));
        else setPacks([]);
        if (signedIn) ui.showToast(errorMessage(e));
      }
    }, typing ? 220 : 0);
    return () => {
      alive = false;
      window.clearTimeout(t);
    };
  }, [tab, q]);

  const newPack = () => (signedIn ? ui.editPack(null) : ui.showToast("Sign in to make your own packs."));

  return (
    <div className="screen">
      <BackdropSlot />
      <PageHeader eyebrow="Packs" title="Card packs" onBack={() => ui.go("home")}>
        <div className="tabs-dark" style={{ marginLeft: 18 }}>
          <button className={tab === "browse" ? "on" : ""} onClick={() => (setTab("browse"))}>
            Browse
          </button>
          <button className={tab === "mine" ? "on" : ""} onClick={() => (signedIn ? (setTab("mine")) : ui.showToast("Sign in to see your packs."))}>
            My packs
          </button>
        </div>
      </PageHeader>
      <div className="row layer" style={{ padding: "0 28px 16px" }}>
        <label className="search-dark">
          <span>
            <Icon name="search" size={18} />
          </span>
          <input placeholder="Search packs" value={q} onChange={(e) => setQ(e.target.value)} />
        </label>
        <div className="grow" />
        <button className="btn primary" onClick={newPack}>
          <Icon name="plus" size={18} />
          New pack
        </button>
      </div>
      <div className="page-body">
        {!packs ? (
          <div className="empty">
            <Spinner />
          </div>
        ) : packs.length === 0 ? (
          <div className="empty">
            <Icon name="cards" size={48} strokeWidth={1.5} />
            <div className="h2">{tab === "mine" ? "No packs yet" : "Nothing matches"}</div>
            <div>{tab === "mine" ? "Make your own cards, or import a pack you already have." : `No results for “${q}”.`}</div>
            {tab === "mine" && (
              <button className="btn primary" onClick={newPack}>
                <Icon name="plus" size={18} />
                Create pack
              </button>
            )}
          </div>
        ) : (
          <div className="grid stagger" style={{ gridTemplateColumns: "repeat(auto-fill, minmax(min(360px, 100%), 1fr))", gap: 18 }}>
            {packs.map((p) => (
              <div key={p.id} className="tile click pack" onClick={() => (setPreview(p))}>
                <div className="deck">
                  <i />
                  <i />
                  <i>{p.name}</i>
                </div>
                <div className="col" style={{ gap: 6, minWidth: 0 }}>
                  <div className="row" style={{ gap: 6 }}>
                    {isNsfw(p) && <span className="tag nsfw">18+</span>}
                    {p.isOfficial ? <span className="tag accent">Official</span> : p.isPublic ? <span className="tag">Community</span> : <span className="tag outline">Private</span>}
                  </div>
                  <div className="h2" style={{ fontSize: 21 }}>
                    {p.name}
                  </div>
                  <div className="muted" style={{ fontSize: 13.5, fontWeight: 600, lineHeight: 1.35, display: "-webkit-box", WebkitLineClamp: 2, WebkitBoxOrient: "vertical", overflow: "hidden" }}>
                    {p.description || "No description."}
                  </div>
                  <div className="grow" />
                  <div className="stats">
                    <span>
                      <b>{p.promptCount}</b> prompts
                    </span>
                    <span>
                      <b>{p.responseCount}</b> answers
                    </span>
                    <span className="grow" />
                    <span>{p.ownerName ?? "Anonymous"}</span>
                  </div>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
      {preview && <PackPreview pack={preview} onClose={() => setPreview(null)} mine={tab === "mine"} />}
    </div>
  );
}

function PackPreview({ pack, onClose, mine }: { pack: PackSummary; onClose: () => void; mine: boolean }) {
  const ui = useUI();
  const signedIn = useAuth((a) => a.status === "signedIn");
  const [reporting, setReporting] = useState(false);
  const [data, setData] = useState<PackData | null>(null);
  const [side, setSide] = useState<"prompts" | "answers">("prompts");
  useEffect(() => {
    loadPacks([pack.id])
      .then(([d]) => setData(d))
      .catch((e) => ui.showToast(errorMessage(e)));
  }, [pack.id]);
  return (
    <Modal onClose={onClose} title={pack.name} eyebrow={pack.isOfficial ? "Official pack" : `By ${pack.ownerName ?? "Anonymous"}`} wide>
      <p className="muted" style={{ margin: "-6px 0 16px", fontWeight: 600, lineHeight: 1.45 }}>
        {pack.description}
      </p>
      <div className="row" style={{ marginBottom: 14 }}>
        <div className="seg">
          {(["prompts", "answers"] as const).map((k) => (
            <button key={k} className={side === k ? "on" : ""} onClick={() => (setSide(k))}>
              {k === "prompts" ? `Prompts · ${pack.promptCount}` : `Answers · ${pack.responseCount}`}
            </button>
          ))}
        </div>
      </div>
      {!data ? (
        <div className="center" style={{ padding: 40 }}>
          <Spinner />
        </div>
      ) : (
        <div className="scroll" style={{ maxHeight: "46vh", margin: "0 -6px", padding: "2px 6px 6px" }}>
          <div className="grid" style={{ gridTemplateColumns: "repeat(3, 1fr)", gap: 10 }}>
            {side === "prompts"
              ? data.prompts.map((p, i) => (
                  <div key={i} className="mini-card prompt" style={{ minHeight: 96, display: "flex", flexDirection: "column", justifyContent: "space-between", gap: 8 }}>
                    <span>{p.text.replace(/_+/g, "______")}</span>
                    {p.pick > 1 && (
                      <span className="tag" style={{ alignSelf: "flex-start" }}>
                        Pick {p.pick}
                      </span>
                    )}
                  </div>
                ))
              : data.responses.map((r, i) => (
                  <div key={i} className="mini-card response" style={{ minHeight: 70 }}>
                    {r}
                  </div>
                ))}
          </div>
        </div>
      )}
      <div className="row" style={{ marginTop: 18, justifyContent: "flex-end" }}>
        {!mine && !pack.isOfficial && signedIn && (
          <button className="btn sm" onClick={() => setReporting(true)} title="Report this pack">
            <Icon name="flag" size={15} /> Report
          </button>
        )}
        <div className="grow" />
        {mine && (
          <button className="btn" onClick={() => (onClose(), ui.editPack(pack.id))}>
            <Icon name="edit" size={18} />
            Edit pack
          </button>
        )}
        <button className="btn dark" onClick={onClose}>
          Close
        </button>
      </div>
      {reporting && <ReportModal what={pack.name} onClose={() => setReporting(false)} onReport={(reason) => api.reportPack(pack.id, reason).then(() => {})} />}
    </Modal>
  );
}
