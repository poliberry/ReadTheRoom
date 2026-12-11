import { useState } from "react";
import { CARD_COST } from "../../shared/types";
import { act, useGame } from "../game/store";
import { Modal, Seg } from "./common";
import { Icon } from "./icons";
import { nope } from "./Nope";

/** Your Card Points in the current game (they're saved to your profile). */
export function useMyCardPoints() {
  return useGame((g) => g.view?.players.find((p) => p.id === g.meId)?.cardPoints ?? 0);
}

/** Small "write a card" button showing your Card Points. */
export function CardPointsButton({ onClick, dark, small = true }: { onClick: () => void; dark?: boolean; small?: boolean }) {
  const points = useMyCardPoints();
  return (
    <button className={`btn ${small ? "sm" : ""} cp-btn ${dark ? "dark" : ""}`} onClick={onClick} title="Write a custom card with Card Points">
      <Icon name="edit" size={16} />
      Write a card
      <span className="cp-count num">{points}</span>
    </button>
  );
}

/** The table dock's round "write a card" button, with your Card Points on its badge. */
export function WriteCardButton({ onClick }: { onClick: () => void }) {
  const points = useMyCardPoints();
  return (
    <button className="dock-btn" onClick={onClick} title={`Write a card with Card Points (you have ${points})`} aria-label="Write a card">
      <Icon name="edit" size={20} />
      <span className="badge cp num">{points}</span>
    </button>
  );
}

export function WriteCardModal({ onClose }: { onClose: () => void }) {
  const points = useMyCardPoints();
  const phase = useGame((g) => g.view?.phase);
  const [kind, setKind] = useState<"response" | "prompt">("response");
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const cost = CARD_COST[kind];
  const clean = text.replace(/\s+/g, " ").trim();
  const blanks = (clean.match(/_+/g) ?? []).length;
  const problem =
    clean.length < 2
      ? ""
      : kind === "response" && blanks
        ? "Answers can't have blanks."
        : kind === "prompt" && blanks > 3
          ? "Three blanks at most."
          : "";
  const inGame = phase !== "lobby" && phase !== "gameOver";
  const afford = points >= cost;

  const create = async () => {
    if (nope(clean)) return;
    setBusy(true);
    await act((c) => c.writeCard(kind, clean));
    setBusy(false);
    if (!useGame.getState().error) onClose();
  };

  return (
    <Modal onClose={onClose} title="Write a card" eyebrow={`${points} Card Point${points === 1 ? "" : "s"}`}>
      <p className="muted" style={{ margin: "0 0 14px", fontWeight: 600, lineHeight: 1.45, fontSize: 14 }}>
        {inGame
          ? "It gets shuffled into this game's deck straight away, so anyone might draw it. It stays in the room for the next game too."
          : "It goes into the deck for the next game in this room."}{" "}
        You earn Card Points when your card wins a round (1-3), when you win a game (2-5), when someone favourites your card (+1), when the card you favourited wins (+1), and for every hour you play (+10).
      </p>
      <Seg
        value={kind}
        onChange={(v) => setKind(v as "response" | "prompt")}
        options={[
          { value: "response", label: `Answer · ${CARD_COST.response} pts` },
          { value: "prompt", label: `Prompt · ${CARD_COST.prompt} pts` },
        ]}
      />
      <div className="write-card-row">
        <div className={`mini-card ${kind}`}>
          <div className="mini-text">{clean ? (kind === "prompt" ? clean.replace(/_+/g, "_____") : clean) : kind === "prompt" ? "Nobody warned me about _." : "A suspiciously damp handshake."}</div>
          <div className="mini-foot">READ THE ROOM</div>
        </div>
        <label className="field grow">
          <span>{kind === "prompt" ? "Prompt (use _ for each blank)" : "Answer"}</span>
          <textarea
            value={text}
            maxLength={140}
            rows={4}
            autoFocus
            placeholder={kind === "prompt" ? "My therapist charges extra for _." : "Something funny, short and versatile."}
            onChange={(e) => setText(e.target.value)}
            onKeyDown={(e) => e.key === "Enter" && !e.shiftKey && (e.preventDefault(), afford && !problem && clean.length >= 2 && create())}
          />
          <span className="muted num" style={{ textAlign: "right", fontSize: 12 }}>
            {problem || `${clean.length}/140`}
          </span>
        </label>
      </div>
      <div className="row" style={{ marginTop: 16 }}>
        {!afford && (
          <span className="muted" style={{ fontWeight: 700, fontSize: 13 }}>
            You need {cost - points} more point{cost - points === 1 ? "" : "s"}. Win some rounds!
          </span>
        )}
        <div className="grow" />
        <button className="btn" onClick={onClose}>
          Cancel
        </button>
        <button className="btn primary" disabled={busy || !afford || !!problem || clean.length < 2} onClick={create}>
          <Icon name="sparkle" size={18} />
          Create for {cost} pt{cost > 1 ? "s" : ""}
        </button>
      </div>
    </Modal>
  );
}
