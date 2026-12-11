import * as THREE from "three";
import type { PublicView, ResponseCard } from "../../shared/types";
import type { CardPose, CardSpec, V3 } from "./Card3D";
import { CARD_H, CARD_W } from "./cardTextures";

export const CAMERA_FOV = 40;
const TAN = Math.tan(((CAMERA_FOV / 2) * Math.PI) / 180);

// world positions of the decks on the table
export const PROMPT_DECK: V3 = [-3.3, 0.05, -0.6];
export const RESPONSE_DECK: V3 = [3.3, 0.05, -0.6];
const PILE_CENTER: V3 = [0.9, 0.03, -0.2];
/** where the table's camera sits */
export const CAM_POS: V3 = [0, 7.4, 7.6];
/** the others sit out on the rail, clear of the cards in play */
const SEAT_R = 5.85;
/** the top of the window the seats use: cards held up to you stay below it */
const SEAT_BAND = 0.3;

export interface LayoutInput {
  view: PublicView;
  hand: ResponseCard[];
  meId: string;
  mySubmitted: ResponseCard[];
  selected: string[]; // selected hand card ids, in order
  judgePick: number | null;
  aspect: number;
  /** the hand card under the pointer: its neighbours make room */
  hovered?: string | null;
  /** the others who've played this round, in the order they did (their cards fly from their seat) */
  submitOrder?: string[];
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

/** The other players, in seat order: clockwise round the table from your left. */
export function seatOrder(players: { id: string }[], meId: string): string[] {
  const ids = players.map((p) => p.id);
  const at = ids.indexOf(meId);
  if (at < 0) return ids;
  return ids.slice(at + 1).concat(ids.slice(0, at));
}

/**
 * Where seat i of k sits on the table (y = felt), at distance r from the middle. You sit at the
 * near edge (your hand); the others spread over the far side, left to right.
 */
export function seatPoint(i: number, k: number, r = SEAT_R): V3 {
  const span = Math.min(110, Math.max(0, 36 * (k - 1))); // wider, and the side seats drop down among the cards
  const deg = 90 + span / 2 - (k > 1 ? (span * i) / (k - 1) : 0);
  const a = (deg * Math.PI) / 180;
  return [Math.cos(a) * r, 0.02, -Math.sin(a) * r * 0.94 + 0.15];
}

const _x = new THREE.Vector3();
const _y = new THREE.Vector3();
const _z = new THREE.Vector3();
const _m = new THREE.Matrix4();
const _e = new THREE.Euler();
const _q = new THREE.Quaternion();
const _fan = new THREE.Quaternion();
/** A card held in a fan at a seat, its back to you. (Held upright they'd show you a sliver from up here, so the fan turns to face the camera.) */
function held(seat: V3, i: number, n: number): CardPose {
  _z.set(seat[0] - CAM_POS[0], seat[1] + 0.3 - CAM_POS[1], seat[2] - CAM_POS[2]).normalize(); // the face looks away from you
  _x.set(0, 1, 0).cross(_z).normalize();
  _y.copy(_z).cross(_x).normalize(); // up the card, and so up the screen
  const spread = Math.min(0.15, 1.2 / Math.max(n, 1));
  const a = (i - (n - 1) / 2) * spread;
  _m.makeBasis(_x, _y, _z);
  _q.setFromRotationMatrix(_m).multiply(_fan.setFromAxisAngle(new THREE.Vector3(0, 0, 1), -a));
  _e.setFromQuaternion(_q, "XYZ");
  const s = 0.46;
  const r = CARD_H * s * 0.75; // the cards turn about a point below their middle, like a held fan
  const up = new THREE.Vector3(0, 1, 0).applyQuaternion(_q);
  // held up clear of the felt: the outer cards of a wide fan reach down by a corner
  const pivotY = seat[1] + 0.25 - _y.y * r;
  _m.makeBasis(_x, _y, _z);
  const base = new THREE.Quaternion().setFromRotationMatrix(_m);
  let low = Infinity;
  for (const k of n > 1 ? [0, n - 1] : [0]) {
    const qk = base.clone().multiply(_fan.setFromAxisAngle(new THREE.Vector3(0, 0, 1), -(k - (n - 1) / 2) * spread));
    const ky = new THREE.Vector3(0, 1, 0).applyQuaternion(qk);
    const kx = new THREE.Vector3(1, 0, 0).applyQuaternion(qk);
    low = Math.min(low, pivotY + ky.y * r - (Math.abs(kx.y) * CARD_W * s) / 2 - (Math.abs(ky.y) * CARD_H * s) / 2);
  }
  const lift = Math.max(0, 0.04 - low);
  const pos: V3 = [
    seat[0] - _y.x * r + up.x * r - _z.x * i * 0.007,
    pivotY + lift + up.y * r - _z.y * i * 0.007,
    seat[2] - _y.z * r + up.z * r - _z.z * i * 0.007,
  ];
  return { space: "world", pos, rot: [_e.x, _e.y, _e.z], faceUp: true, scale: s };
}

/** The name of the pack a card came from (shown small on the card's face). */
const packOf = (view: PublicView, packId: string | undefined) => (packId ? view.packNames?.[packId] : undefined);

export function computeLayout(inp: LayoutInput): CardSpec[] {
  const { view, hand, meId, mySubmitted, selected, judgePick, aspect, hovered, submitOrder = [] } = inp;
  const specs: CardSpec[] = [];
  const isCzar = view.czarId === meId;
  const pick = view.prompt?.pick ?? 1;
  const round = view.round;
  const phase = view.phase;
  const iSubmitted = !!view.players.find((p) => p.id === meId)?.submitted;

  // camera-space helpers
  const hhAt = (d: number) => d * TAN;
  const hwAt = (d: number) => d * TAN * aspect;

  // ---- the others' hands: a fan of card backs at each seat ----
  const handSize = view.settings.handSize ?? 10;
  const seatIds = seatOrder(view.players, meId);
  const heldCount: Record<string, number> = {};
  if (phase !== "lobby" && phase !== "gameOver") {
    for (const p of view.players) {
      if (p.id === meId) continue;
      let n = handSize;
      if ((phase === "submitting" || phase === "judging" || phase === "reveal") && p.submitted && p.id !== view.czarId)
        n -= pick * (view.doubles?.includes(p.id) ? 2 : 1);
      n = Math.max(0, Math.min(12, n));
      heldCount[p.id] = n;
      const seat = seatPoint(seatIds.indexOf(p.id), seatIds.length);
      for (let c = 0; c < n; c++)
        specs.push({ key: `seat-${p.id}-${c}`, kind: "response", text: "", pose: held(seat, c, n), spawn: worldFlat(RESPONSE_DECK, 0, false) });
    }
  }

  // ---- prompt choices (the judge picks this round's prompt) ----
  if (phase === "choosing" && view.promptChoices.length) {
    const d = 7;
    const hw = hwAt(d);
    const n = view.promptChoices.length;
    const scale = Math.min(1.3, (hw * 2 * 0.8) / (n * CARD_W * 1.18));
    const cy = Math.min(0.55, hhAt(d) * (1 - 2 * SEAT_BAND) - (CARD_H * scale) / 2 - 0.18); // below the seats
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
          pos: [t * gap, cy + (picked ? 0.18 : 0), -d + (picked ? 0.3 : 0)],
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
      pose = { space: "camera", pos: [-Math.min(1.5, hw * 0.3), Math.min(0.35, hh * (1 - 2 * SEAT_BAND) - (CARD_H * 1.25) / 2), -d], rot: [0, 0.12, 0.02], scale: 1.25, faceUp: true };
    } else {
      // judging / reveal: pinned on the left
      const s = 1.15;
      pose = { space: "camera", pos: [-hw + (CARD_W * s) / 2 + 0.35, hh * (1 - 2 * SEAT_BAND) - (CARD_H * s) / 2, -d], rot: [0, 0.18, 0.02], scale: s, faceUp: true };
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
        [PILE_CENTER[0] + Math.cos(angle) * rad + j * 0.18, PILE_CENTER[1] + (s * pick + j) * 0.014, PILE_CENTER[2] + Math.sin(angle) * rad * 0.7 + j * 0.05],
        (r - 0.5) * 1.4 + j * 0.15,
        false,
        1.05,
      );
    };
    // your own answers face down like everyone's until the reveal (two piles if you bought a second
    // answer). They have their own keys:
    // the others' face-down cards keep theirs as you play, so yours flies out of your hand instead
    // of taking over a card someone else already put down.
    const minePiles = mySubmitted.length ? Math.max(1, Math.round(mySubmitted.length / pick)) : 0;
    mySubmitted.forEach((c, j) =>
      specs.push({
        key: `pile-${round}-m${Math.floor(j / pick)}-${j % pick}`,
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
      // from the hand of whoever played it (the cards leaving their fan are the last ones)
      const by = submitOrder[s];
      for (let j = 0; j < pick; j++) {
        specs.push({
          key: `pile-${round}-${s}-${j}`,
          spawnFromKey: by ? `seat-${by}-${(heldCount[by] ?? 0) + j}` : undefined,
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
    const top = hh * (1 - 2 * SEAT_BAND); // below the seats
    const bottom = -hh + 0.6; // clear of the big button in the corner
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
          spawnFromKey: `pile-${round}-m0-${j}`,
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
    const scale = Math.min(0.85, (hh * 2 * 0.29) / CARD_H);
    const spacing = Math.min(CARD_W * scale * 0.8, (hw * 2 * 0.8) / Math.max(n, 1));
    // the hovered card's neighbours lean away so it shows in full: the ones on top of it (to its
    // right) by the whole overlap, the ones under it by a little
    const hov = lowered || !hovered ? -1 : hand.findIndex((h) => h.id === hovered);
    const overlap = Math.max(0, CARD_W * scale * 1.08 - spacing);
    hand.forEach((c, i) => {
      const t = i - (n - 1) / 2;
      const selIdx = selected.indexOf(c.id);
      const sel = selIdx >= 0;
      const push = hov >= 0 && i !== hov ? overlap * (i > hov ? 0.75 : -0.35) : 0;
      const baseY = -hh + CARD_H * scale * 0.22 - (lowered ? (away ? 1.0 : 0.45) : 0);
      specs.push({
        key: c.id,
        kind: "response",
        text: c.text,
        pack: packOf(view, c.packId),
        pose: {
          space: "camera",
          pos: [t * spacing + push, baseY - t * t * 0.012 + (sel ? 0.36 : 0), -d + i * 0.004 + (sel ? 0.1 : 0)],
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
