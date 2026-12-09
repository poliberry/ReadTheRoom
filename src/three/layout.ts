import type { PublicView, ResponseCard } from "../../shared/types";
import type { CardPose, CardSpec, V3 } from "./Card3D";
import { CARD_H, CARD_W } from "./cardTextures";

export const CAMERA_FOV = 40;
const TAN = Math.tan(((CAMERA_FOV / 2) * Math.PI) / 180);

// world positions of the decks on the table
export const PROMPT_DECK: V3 = [-3.3, 0.05, -0.6];
export const RESPONSE_DECK: V3 = [3.3, 0.05, -0.6];
const PILE_CENTER: V3 = [0.9, 0.03, -0.2];

export interface LayoutInput {
  view: PublicView;
  hand: ResponseCard[];
  meId: string;
  mySubmitted: ResponseCard[];
  selected: string[]; // selected hand card ids, in order
  judgePick: number | null;
  aspect: number;
}

function hash(str: string) {
  let h = 2166136261;
  for (let i = 0; i < str.length; i++) h = Math.imul(h ^ str.charCodeAt(i), 16777619);
  return ((h >>> 0) % 1000) / 1000;
}

const worldFlat = (pos: V3, yaw = 0, faceUp = false, scale = 1): CardPose => ({
  space: "world",
  pos,
  rot: [-Math.PI / 2, 0, yaw],
  faceUp,
  scale,
});

/** The name of the pack a card came from (shown small on the card's face). */
const packOf = (view: PublicView, packId: string | undefined) => (packId ? view.packNames?.[packId] : undefined);

export function computeLayout(inp: LayoutInput): CardSpec[] {
  const { view, hand, meId, mySubmitted, selected, judgePick, aspect } = inp;
  const specs: CardSpec[] = [];
  const isCzar = view.czarId === meId;
  const pick = view.prompt?.pick ?? 1;
  const round = view.round;
  const phase = view.phase;
  const iSubmitted = !!view.players.find((p) => p.id === meId)?.submitted;

  // camera-space helpers
  const hhAt = (d: number) => d * TAN;
  const hwAt = (d: number) => d * TAN * aspect;

  // ---- prompt choices (the judge picks this round's prompt) ----
  if (phase === "choosing" && view.promptChoices.length) {
    const d = 7;
    const hw = hwAt(d);
    const n = view.promptChoices.length;
    const scale = Math.min(1.5, (hw * 2 * 0.8) / (n * CARD_W * 1.18));
    const gap = CARD_W * scale * 1.18;
    view.promptChoices.forEach((p, i) => {
      const t = i - (n - 1) / 2;
      const picked = isCzar && judgePick === i;
      specs.push({
        key: `choice-${p.id}`,
        kind: "prompt",
        text: isCzar ? p.text : "",
        pick: p.pick,
        pack: isCzar ? packOf(view, p.packId) : undefined,
        pose: {
          space: "camera",
          pos: [t * gap, 0.55 + (picked ? 0.18 : 0), -d + (picked ? 0.3 : 0)],
          rot: [0, 0, -t * 0.03],
          faceUp: isCzar,
          scale,
        },
        spawn: worldFlat(PROMPT_DECK, 0, false),
        interactive: isCzar,
        glow: picked ? "#e9b23a" : null,
      });
    });
  }

  // ---- prompt card ----
  if (view.prompt && phase !== "gameOver") {
    const d = 7;
    const hh = hhAt(d);
    const hw = hwAt(d);
    let pose: CardPose;
    if (phase === "submitting") {
      pose = { space: "camera", pos: [-Math.min(1.5, hw * 0.3), 0.35, -d], rot: [0, 0.12, 0.02], scale: 1.45, faceUp: true };
    } else {
      // judging / reveal: pinned on the left
      const s = 1.25;
      pose = { space: "camera", pos: [-hw + (CARD_W * s) / 2 + 0.35, hh - (CARD_H * s) / 2 - 1.05, -d], rot: [0, 0.18, 0.02], scale: s, faceUp: true };
    }
    specs.push({
      key: `prompt-${view.prompt.id}`,
      kind: "prompt",
      text: view.prompt.text,
      pick: view.prompt.pick,
      pack: packOf(view, view.prompt.packId),
      pose,
      spawn: worldFlat(PROMPT_DECK, 0, false),
      spawnFromKey: `choice-${view.prompt.id}`,
    });
  }

  // ---- submissions ----
  if (phase === "submitting") {
    // face-down pile on the table
    let slot = 0;
    const pileSlot = (j: number, s: number): CardPose => {
      const r = hash(`${round}-${s}`);
      const angle = s * 2.2 + r;
      const rad = 0.25 + (s % 3) * 0.28;
      return worldFlat(
        [PILE_CENTER[0] + Math.cos(angle) * rad + j * 0.18, PILE_CENTER[1] + s * 0.006 + j * 0.003, PILE_CENTER[2] + Math.sin(angle) * rad * 0.7 + j * 0.05],
        (r - 0.5) * 1.4 + j * 0.15,
        false,
        1.05,
      );
    };
    // your own answers face up (two piles if you bought a second answer)
    const minePiles = mySubmitted.length ? Math.max(1, Math.round(mySubmitted.length / pick)) : 0;
    mySubmitted.forEach((c, j) =>
      specs.push({
        key: `pile-${round}-${Math.floor(j / pick)}-${j % pick}`,
        spawnFromKey: c.id,
        kind: "response",
        text: c.text,
        pack: packOf(view, c.packId),
        pose: pileSlot(j % pick, Math.floor(j / pick)),
      }),
    );
    slot = minePiles;
    const others = view.submissions.length - minePiles;
    for (let s = 0; s < others; s++, slot++) {
      for (let j = 0; j < pick; j++) {
        specs.push({
          key: `pile-${round}-${slot}-${j}`,
          kind: "response",
          text: "",
          pose: pileSlot(j, slot),
          spawn: { space: "camera", pos: [((slot * 1.7) % 6) - 3, 3.2, -7], rot: [0, 0, 0.6], faceUp: false, scale: 0.8 },
        });
      }
    }
  } else if ((phase === "judging" || phase === "reveal") && view.submissions.length) {
    const d = 7;
    const hh = hhAt(d);
    const hw = hwAt(d);
    const n = view.submissions.length;
    const left = -hw + 2.35;
    const right = hw - 0.25;
    const top = hh - 1.0;
    const bottom = -hh + 0.25;
    // multi-card answers sit side by side (a small gap between cards), not stacked
    const STEP = 1.05;
    const groupW = (s: number) => CARD_W * s * (1 + (pick - 1) * STEP);
    // choose rows/scale to fit
    let best = { rows: 1, perRow: n, scale: 0.5 };
    for (let rows = 1; rows <= 3; rows++) {
      const perRow = Math.ceil(n / rows);
      const sW = (right - left) / (perRow * (1 + (pick - 1) * STEP) * CARD_W * 1.1);
      const sH = (top - bottom) / (rows * CARD_H * 1.08);
      const scale = Math.min(sW, sH, 1.12);
      if (scale > best.scale) best = { rows, perRow, scale };
    }
    const { perRow, scale } = best;
    const rows = Math.ceil(n / perRow);
    // pack cells tightly and centre the grid in the free area beside the prompt
    const cellW = Math.min((right - left) / perRow, groupW(scale) * 1.14);
    const cellH = Math.min((top - bottom) / rows, CARD_H * scale * 1.1);
    const gridLeft = left + (right - left - cellW * perRow) / 2;
    const gridTop = (top + bottom) / 2 + (cellH * rows) / 2 + 0.15;
    view.submissions.forEach((sub, i) => {
      const row = Math.floor(i / perRow);
      const col = i % perRow;
      const inRow = Math.min(perRow, n - row * perRow);
      const rowOffset = ((perRow - inRow) * cellW) / 2;
      const cx = gridLeft + rowOffset + cellW * (col + 0.5);
      const cy = gridTop - cellH * (row + 0.5);
      const won = phase === "reveal" && view.winningIndex === i;
      const lose = phase === "reveal" && view.winningIndex !== i;
      const picked = phase === "judging" && judgePick === i;
      const cards = sub.cards ?? [];
      const sc = won ? scale * 1.12 : scale;
      const gw = groupW(sc);
      for (let j = 0; j < Math.max(cards.length, pick); j++) {
        const c = cards[j];
        const x = cx - gw / 2 + (CARD_W * sc) / 2 + j * CARD_W * sc * STEP;
        const y = cy;
        specs.push({
          key: `pile-${round}-${i}-${j}`,
          kind: "response",
          text: c?.text ?? "",
          pack: c ? packOf(view, c.packId) : undefined,
          pose: {
            space: "camera",
            pos: [x, y + (won ? 0.1 : 0), -d + j * 0.02 + (won || picked ? 0.25 : 0)],
            rot: [0, 0, 0],
            faceUp: !!c,
            scale: sc,
          },
          spawn: worldFlat(PILE_CENTER, 0, false),
          interactive: phase === "judging" && isCzar,
          glow: won ? "#e9b23a" : picked ? "#e8472b" : null,
          dim: lose,
        });
      }
    });
  }

  // ---- hand ----
  if (phase !== "gameOver" && phase !== "lobby") {
    const d = 5;
    const hh = hhAt(d);
    const hw = hwAt(d);
    const away = phase === "judging" || phase === "reveal";
    const lowered = isCzar || iSubmitted || away;
    const n = hand.length;
    const scale = Math.min(1, (hh * 2 * 0.36) / CARD_H);
    const spacing = Math.min(CARD_W * scale * 0.82, (hw * 2 * 0.86) / Math.max(n, 1));
    hand.forEach((c, i) => {
      const t = i - (n - 1) / 2;
      const selIdx = selected.indexOf(c.id);
      const sel = selIdx >= 0;
      const baseY = -hh + CARD_H * scale * 0.36 - (lowered ? (away ? 1.2 : 0.55) : 0);
      specs.push({
        key: c.id,
        kind: "response",
        text: c.text,
        pack: packOf(view, c.packId),
        pose: {
          space: "camera",
          pos: [t * spacing, baseY - t * t * 0.012 + (sel ? 0.42 : 0), -d + i * 0.004 + (sel ? 0.1 : 0)],
          rot: [0, 0, -t * 0.035],
          faceUp: true,
          scale,
        },
        spawn: worldFlat(RESPONSE_DECK, 0, false),
        interactive: !lowered,
        hoverLift: true,
        narrow: n > 4,
        selectedOrder: sel && pick > 1 ? selIdx + 1 : undefined,
        glow: sel ? "#e8472b" : null,
        dim: isCzar && phase === "submitting",
      });
    });
  }

  return specs;
}
