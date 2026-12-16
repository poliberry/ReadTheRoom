// Chaos on the web table: event banner and chip, the ⚡ perk sheet, the draft, votes, and pile stamps.
import { useEffect, useRef, useState } from "react";
import { CHAOS_EVENTS, PERKS, type ChaosMine, type ChaosNote, type PerkId, type PerkRequest, type PileChaos } from "../../shared/chaos";
import type { PublicSubmission, PublicView } from "../../shared/types";
import { act, useGame } from "../game/store";
import { serverOffset } from "../lib/api";
import { useUI } from "../lib/ui";
import { Modal } from "../ui/common";
import { Icon } from "../ui/icons";
import { sfx } from "../ui/sound";

const BANNER_MS = 3000;

const nameIn = (view: PublicView, meId: string) => (id: string | null | undefined) =>
  !id ? "Someone" : id === meId ? "You" : (view.players.find((p) => p.id === id)?.name ?? "Someone");

/** The Mutiny judge plays too; in Sudden Death only the contenders play. */
export function chaosSits(view: PublicView, meId: string) {
  const c = view.chaos;
  const judge = view.czarId === meId && c?.event !== "mutiny";
  const benched = !!c?.suddenDeath && !c.suddenDeath.includes(meId);
  return { judge, benched };
}

function useNow(on: boolean) {
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    if (!on) return;
    const t = window.setInterval(() => setNow(Date.now()), 200);
    return () => window.clearInterval(t);
  }, [on]);
  return now + serverOffset;
}

function noteText(n: ChaosNote, name: (id: string | null) => string): string | null {
  switch (n.kind) {
    case "perk":
      if (n.perk === "object") return `⚖️ ${name(n.by)} objected! Vote on it.`;
      return `${PERKS[n.perk].icon} ${n.by ? name(n.by) : "Someone"} used ${PERKS[n.perk].name}`;
    case "blocked":
      return `🛡️ ${name(n.playerId)}'s Plot Armour blocked ${n.perk === "bankrupt" ? "Bankrupt" : PERKS[n.perk].name}`;
    case "steal":
      return "🫳 Someone picked a pocket…";
    case "bankrupt":
      return `💸 ${name(n.playerId)} put a point in the pot`;
    case "earned":
      return `⚡ ${name(n.playerId)} ${n.how === "shop" ? "bought" : "earned"} a perk${n.how === "streak" ? " (two wins in a row)" : n.how === "catchUp" ? " (catch-up)" : ""}`;
    case "verdict":
      if (n.vote === "corrupt") return n.flipped ? "💰 Corrupt! The point is taken back" : "💰 The table let the bribe stand";
      if (n.vote === "overrule") return n.flipped ? "📣 Overruled! The point flips" : "📣 The judge's pick stands";
      if (n.vote === "appeal") return n.flipped ? "⚖️ Objection sustained: the point flips" : "⚖️ Objection overruled";
      return null;
    default:
      return null;
  }
}

export function ChaosHud({ view, meId, spectator, selected }: { view: PublicView; meId: string; spectator: boolean; selected: string[] }) {
  const c = view.chaos!;
  const mine = useGame((g) => (spectator ? null : g.chaos));
  const ui = useUI();
  const name = nameIn(view, meId);
  const [banner, setBanner] = useState<{ key: string; at: number } | null>(null);
  const [sheet, setSheet] = useState(false);
  const seen = useRef(c.feed.at(-1)?.seq ?? 0);

  // the feed: a banner for each event, a toast for the rest
  useEffect(() => {
    const fresh = c.feed.filter((n) => n.seq > seen.current);
    if (!fresh.length) return;
    seen.current = fresh.at(-1)!.seq;
    for (const n of fresh) {
      if (n.kind === "event") {
        setBanner({ key: `${n.seq}`, at: Date.now() });
        sfx.yourTurn();
      } else if (n.kind === "steal" || n.kind === "bankrupt") sfx.lose();
      const text = noteText(n, name);
      if (text) ui.showToast(text);
    }
  }, [c.feed.at(-1)?.seq]);
  useEffect(() => {
    if (!banner) return;
    const t = window.setTimeout(() => setBanner(null), BANNER_MS);
    return () => window.clearTimeout(t);
  }, [banner?.key]);

  // things only you are told
  const told = useRef<{ peeked?: number; strings?: number; peek?: number }>({});
  useEffect(() => {
    if (mine?.peeked && told.current.peeked !== view.round) {
      told.current.peeked = view.round;
      ui.showToast("👀 Someone peeked at your card");
    }
    if (mine?.puppetedBy && told.current.strings !== view.round) {
      told.current.strings = view.round;
      ui.showToast(`🎭 ${name(mine.puppetedBy)} is choosing your card this round`);
    }
    if (mine?.peek && told.current.peek !== view.round) {
      told.current.peek = view.round;
      setSheet(true);
    }
  }, [mine?.peeked, mine?.puppetedBy, mine?.peek, view.round]);

  // the draft opens by itself once
  const drafted = useRef(false);
  useEffect(() => {
    if (mine?.draft && !drafted.current) {
      drafted.current = true;
      setSheet(true);
    }
  }, [!!mine?.draft]);

  const ev = c.event ? CHAOS_EVENTS[c.event] : null;
  const showBanner = !!banner && !!ev;
  const fuse = c.event === "hotPotato" && view.phase === "submitting" && view.deadline;
  const now = useNow(!!fuse || view.phase === "vote");
  const held = mine?.perks.length ?? 0;
  const inGame = view.phase !== "lobby" && view.phase !== "gameOver";

  return (
    <>
      {showBanner && (
        <div className={`chaos-banner ev-${c.event}`} key={banner!.key}>
          <div className="card-flip">
            <span className="ico">{ev!.icon}</span>
            <span className="nm">{ev!.name}</span>
            <span className="tx">{ev!.text}</span>
          </div>
        </div>
      )}
      {inGame && (
        <div className="chaos-strip">
          {ev && !showBanner && (
            <span className={`chaos-chip ev-${c.event}`} title={ev.text}>
              {ev.icon} {ev.name}
            </span>
          )}
          {!c.suddenDeath && c.matchPoint.length > 0 && (
            <span className="chaos-chip match" title="One point from winning">
              🎯 Match point: {c.matchPoint.map(name).join(", ")}
            </span>
          )}
          {c.pot > 0 && (
            <span className="chaos-chip pot" title="The next round's winner takes it">
              🏺 Pot {c.pot}
            </span>
          )}
        </div>
      )}
      {fuse && <Fuse deadline={view.deadline!} now={now} />}
      {!spectator && mine && inGame && (
        <button className={`perk-btn ${mine.draft ? "pulse" : ""}`} onClick={() => setSheet(true)} title="Your perks">
          <Icon name="bolt" size={18} strokeWidth={2.6} />
          {mine.draft ? "Pick" : held}
        </button>
      )}
      {sheet && mine && <PerkSheet view={view} meId={meId} mine={mine} selected={selected} onClose={() => setSheet(false)} />}
      {mine?.puppet && view.phase === "submitting" && <PuppetPicker view={view} meId={meId} mine={mine} now={now} />}
      {view.phase === "vote" && c.vote && <VotePanel view={view} meId={meId} mine={mine} now={now} spectator={spectator} />}
    </>
  );
}

function Fuse({ deadline, now }: { deadline: number; now: number }) {
  const total = useRef(Math.max(1000, deadline - now));
  const left = Math.max(0, deadline - now);
  const frac = Math.min(1, left / total.current);
  return (
    <div className="fuse" aria-hidden>
      <div className="burn" style={{ width: `${frac * 100}%` }}>
        <span className="spark">💣</span>
      </div>
    </div>
  );
}

function PerkSheet({ view, meId, mine, selected, onClose }: { view: PublicView; meId: string; mine: ChaosMine; selected: string[]; onClose: () => void }) {
  const c = view.chaos!;
  const name = nameIn(view, meId);
  const [targeting, setTargeting] = useState(false);
  const me = view.players.find((p) => p.id === meId);
  const go = (req: PerkRequest) => {
    sfx.play();
    act((ctl) => ctl.perk(req));
    onClose();
  };
  const sits = chaosSits(view, meId);
  const playing = view.phase === "submitting" && !sits.judge && !sits.benched && !me?.waiting;
  const when: Record<PerkId, boolean> = {
    pickpocket: playing,
    double: playing,
    veto: view.phase === "submitting" && view.czarId !== meId && !c.vetoBy,
    peek: playing,
    bribe: playing,
    puppet: playing,
    object: view.phase === "reveal" && !mine.objected && view.roundWinnerId !== meId && view.czarId !== meId,
    armour: false,
  };
  const targets = view.players.filter((p) => p.id !== meId && !p.submitted && !p.waiting && (p.id !== view.czarId || c.event === "mutiny"));

  return (
    <Modal onClose={onClose} title={mine.draft ? "Draft a perk" : "Your perks"} eyebrow={`Chaos · ${c.level === "lots" ? "Lots" : "Some"}`}>
      <div className="perk-sheet">
        {mine.peek && (
          <div className="peek-card">
            <span className="eyebrow">👀 You peeked</span>
            {mine.peek.map((card) => (
              <div key={card.id} className="peek-text">
                “{card.text}”
              </div>
            ))}
          </div>
        )}
        {mine.draft && (
          <>
            <p className="muted perk-help">Pick one to keep. Only you see which.</p>
            <div className="perk-list">
              {mine.draft.map((p) => (
                <button key={p} className="perk-row pick" onClick={() => go({ draft: p })}>
                  <span className="ico">{PERKS[p].icon}</span>
                  <span className="txt">
                    <b>{PERKS[p].name}</b>
                    <small>{PERKS[p].text}</small>
                  </span>
                </button>
              ))}
            </div>
          </>
        )}
        {!mine.draft && !mine.perks.length && <p className="muted perk-help">No perks right now. {c.level === "lots" ? "Win two in a row, catch up from last place, or buy one." : ""}</p>}
        {!mine.draft && mine.perks.length > 0 && (
          <div className="perk-list">
            {mine.perks.map((p, i) => (
              <div key={`${p}-${i}`} className="perk-row">
                <span className="ico">{PERKS[p].icon}</span>
                <span className="txt">
                  <b>{PERKS[p].name}</b>
                  <small>{PERKS[p].text}</small>
                </span>
                {p === "armour" ? (
                  <span className="tag ghost">Always on</span>
                ) : p === "bribe" ? (
                  <span className="row" style={{ gap: 4 }}>
                    {[1, 2, 3].map((n) => (
                      <button key={n} className="btn sm" disabled={!when.bribe || (me?.cardPoints ?? 0) < n} onClick={() => go({ use: "bribe", amount: n })}>
                        {n}
                      </button>
                    ))}
                  </span>
                ) : p === "puppet" ? (
                  <button className="btn sm mustard" disabled={!when.puppet || !targets.length} onClick={() => setTargeting(!targeting)}>
                    Use
                  </button>
                ) : (
                  <button className="btn sm mustard" disabled={!when[p]} onClick={() => go(p === "pickpocket" && selected[0] ? { use: p, card: selected[0] } : { use: p })}>
                    Use
                  </button>
                )}
              </div>
            ))}
          </div>
        )}
        {targeting && (
          <div className="perk-targets">
            <span className="eyebrow">Whose card do you choose?</span>
            <div className="row" style={{ gap: 6, flexWrap: "wrap" }}>
              {targets.map((p) => (
                <button key={p.id} className="btn sm" onClick={() => go({ use: "puppet", target: p.id })}>
                  {name(p.id)}
                </button>
              ))}
            </div>
          </div>
        )}
        {c.shop !== null && !mine.draft && mine.perks.length < 2 && (view.phase === "choosing" || view.phase === "submitting") && !c.suddenDeath && (
          <button className="btn sm perk-buy" disabled={(me?.cardPoints ?? 0) < c.shop} onClick={() => go({ buy: true })}>
            <Icon name="bolt" size={14} /> Buy a random perk · {c.shop} Card Points
          </button>
        )}
      </div>
    </Modal>
  );
}

function PuppetPicker({ view, meId, mine, now }: { view: PublicView; meId: string; mine: ChaosMine; now: number }) {
  const p = mine.puppet!;
  const left = Math.max(0, Math.ceil((p.until - now) / 1000));
  return (
    <Modal title={`Choose ${nameIn(view, meId)(p.target)}'s card`} eyebrow={`🎭 Puppet Master · ${left}s`}>
      <div className="perk-list">
        {p.cards.map((card) => (
          <button key={card.id} className="perk-row pick" onClick={() => act((ctl) => ctl.perk({ puppet: card.id }))}>
            <span className="txt">
              <b>“{card.text}”</b>
            </span>
          </button>
        ))}
      </div>
    </Modal>
  );
}

const VOTE_TITLES = { overrule: "📣 Audience Overrule", corrupt: "💰 Bribed! Corrupt?", appeal: "⚖️ I Object!", mutiny: "🏴‍☠️ Mutiny: vote for the best" } as const;

function VotePanel({ view, meId, mine, now, spectator }: { view: PublicView; meId: string; mine: ChaosMine | null; now: number; spectator: boolean }) {
  const v = view.chaos!.vote!;
  const left = Math.max(0, Math.ceil((v.ends - now) / 1000));
  const canVote = !spectator && !!mine?.canVote;
  const answer = (pile: number | null) => {
    const sub = pile == null ? null : view.submissions[pile];
    return sub?.cards?.map((x) => x.text).join(" / ") ?? "";
  };
  const who =
    v.kind === "appeal"
      ? `${nameIn(view, meId)(v.by)} wants the point. The others decide.`
      : v.kind === "overrule"
        ? "The audience can flip the point with ⅔ of the vote."
        : v.kind === "corrupt"
          ? "A bribe won. If most say Corrupt, the point is taken back."
          : "No judge this round. You can't vote for your own card.";
  return (
    <div className="vote-panel" key={`${view.round}-${v.kind}`}>
      <div className="vote-head">
        <b>{VOTE_TITLES[v.kind]}</b>
        <span className="vote-clock">{left}s</span>
      </div>
      <div className="vote-sub">{who}</div>
      <div className="vote-options">
        {v.options.map((o, i) => (
          <button
            key={i}
            className={`vote-opt ${mine?.ballot === i ? "on" : ""} ${v.pick === i ? "standing" : ""}`}
            disabled={!canVote || (v.kind === "mutiny" && o.pile != null && mine != null && view.submissions[o.pile]?.cards?.every((c) => useGame.getState().mySubmitted.some((m) => m.id === c.id)))}
            onClick={() => {
              sfx.select();
              act((ctl) => ctl.ballot(i));
            }}
          >
            <span className="lb">{o.label}</span>
            {o.pile != null && <span className="ans">{answer(o.pile)}</span>}
          </button>
        ))}
      </div>
      <div className="vote-foot">
        {canVote ? (mine?.ballot != null ? "Voted. You can change it until the clock runs out." : "Tap to vote.") : "The table is voting…"}
        {v.crowd > 0 && ` · ${v.crowd} from the audience`}
      </div>
    </div>
  );
}

/** Chips and stamps on a pile: the gold chip, a bribe, a grudge, then what happened at the reveal. */
export function PileStamps({ sub, view, meId }: { sub: PublicSubmission; view: PublicView; meId: string }) {
  const x: PileChaos | undefined = sub.chaos;
  if (!x) return null;
  const name = nameIn(view, meId);
  return (
    <div className="pile-stamps">
      {x.chip && (
        <span className="stamp chip" title="Double or Nothing">
          🎲 ×2
        </span>
      )}
      {x.bribe && <span className="stamp bribe">💰 {view.phase === "reveal" || view.phase === "gameOver" ? "BRIBED" : x.bribe}</span>}
      {x.grudge && <span className="stamp grudge">✋ {name(x.grudge)}'s veto</span>}
      {x.stolenFrom && <span className="stamp stolen">STOLEN from {name(x.stolenFrom)}</span>}
      {x.puppetBy && <span className="stamp puppet">🎭 {name(x.puppetBy)}</span>}
      {x.burnt && <span className="stamp burnt">💣 Burnt</span>}
      {x.points !== undefined && x.points !== 0 && <span className={`stamp pts ${x.points > 0 ? "up" : "down"}`}>{x.points > 0 ? `+${x.points}` : x.points}</span>}
    </div>
  );
}

/** Perk count and Plot Armour on a player's plate. */
export function PlateChaos({ view, id }: { view: PublicView; id: string }) {
  const c = view.chaos;
  if (!c) return null;
  const n = c.held[id] ?? 0;
  const armour = c.armour.includes(id);
  const out = c.suddenDeath && !c.suddenDeath.includes(id) && view.phase !== "gameOver";
  if (!n && !out) return null;
  return (
    <span className="plate-chaos">
      {armour && <span title="Plot Armour">🛡️</span>}
      {n > (armour ? 1 : 0) && <span title="Perks held">⚡{n - (armour ? 1 : 0)}</span>}
      {out && <span title="Sitting out Sudden Death">☠️</span>}
    </span>
  );
}

/** Banner text for Chaos moments, or null to keep the usual one. */
export function chaosCallout(view: PublicView, meId: string): { big: string; tone: string; small: string } | null {
  const c = view.chaos;
  if (view.phase === "vote") return { big: "Vote!", tone: "accent", small: "" };
  if (view.phase === "submitting" && c?.suddenDeath && chaosSits(view, meId).benched && view.czarId !== meId)
    return { big: "Sudden Death", tone: "", small: "Only the players on match point play. Winner takes the game." };
  return null;
}
