import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { AdaptiveDpr, useDpr, useShadows } from "./adaptiveDpr";
import { Canvas, useThree } from "@react-three/fiber";
import * as THREE from "three";
import { useSettings } from "../lib/settings";
import { Card3D, dealClock } from "./Card3D";
import { backTexture, CARD_H, CARD_W, cardGeometry } from "./cardTextures";
import { useLook, type Look, type TableTheme } from "./look";
import { CAM_POS, CAMERA_FOV, computeLayout, PROMPT_DECK, RESPONSE_DECK, seatOrder, seatPoint, type LayoutInput } from "./layout";

function SceneColors() {
  const bg = useLook((l) => l.table.bg);
  return (
    <>
      <color attach="background" args={[bg]} />
      <fog attach="fog" args={[bg, 13, 28]} />
    </>
  );
}

function CameraRig() {
  const { camera } = useThree();
  useEffect(() => {
    camera.position.set(0, 7.4, 7.6);
    camera.lookAt(0, -0.2, 0.2);
    camera.updateMatrixWorld();
  }, [camera]);
  return null;
}

let felt: { id: string; tex: THREE.CanvasTexture } | null = null;
/** Baize in the current table theme, with a soft lamp falloff and fibre noise
 *  (drawn once per theme, shared by both scenes). */
export function feltTexture(theme: TableTheme) {
  if (felt?.id !== theme.name) {
    felt?.tex.dispose();
    felt = { id: theme.name, tex: drawFelt(theme) };
  }
  return felt.tex;
}

function drawFelt(theme: TableTheme) {
  const size = 1024;
  const c = document.createElement("canvas");
  c.width = c.height = size;
  const ctx = c.getContext("2d")!;
  const g = ctx.createRadialGradient(size / 2, size / 2, 40, size / 2, size / 2, size / 2);
  g.addColorStop(0, theme.felt[0]);
  g.addColorStop(0.65, theme.felt[1]);
  g.addColorStop(1, theme.felt[2]);
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, size, size);
  const img = ctx.getImageData(0, 0, size, size);
  for (let i = 0; i < img.data.length; i += 4) {
    const n = (Math.random() - 0.5) * 10;
    img.data[i] += n;
    img.data[i + 1] += n;
    img.data[i + 2] += n;
  }
  ctx.putImageData(img, 0, 0);
  // printed play-area line
  ctx.strokeStyle = theme.line;
  ctx.lineWidth = 5;
  ctx.setLineDash([22, 16]);
  ctx.beginPath();
  ctx.arc(size / 2, size / 2, 330, 0, Math.PI * 2);
  ctx.stroke();
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 8;
  return t;
}

function Table() {
  const table = useLook((l) => l.table);
  const felt = feltTexture(table);
  return (
    <group>
      <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, -1.2, 0]} receiveShadow>
        <planeGeometry args={[80, 80]} />
        <meshStandardMaterial color={table.floor} roughness={1} />
      </mesh>
      {/* walnut body */}
      <mesh position={[0, -0.28, 0]} receiveShadow castShadow>
        <cylinderGeometry args={[6.7, 6.5, 0.52, 96]} />
        <meshStandardMaterial color={table.body} roughness={0.55} metalness={0.05} />
      </mesh>
      <mesh position={[0, 0.005, 0]} rotation={[-Math.PI / 2, 0, 0]} receiveShadow>
        <circleGeometry args={[6.15, 96]} />
        <meshStandardMaterial map={felt} roughness={0.96} />
      </mesh>
      {/* padded rail */}
      <mesh position={[0, 0.03, 0]} rotation={[-Math.PI / 2, 0, 0]} castShadow>
        <torusGeometry args={[6.35, 0.2, 20, 128]} />
        <meshStandardMaterial color={table.rim} roughness={0.38} metalness={0.08} />
      </mesh>
    </group>
  );
}

const pileMats = new Map<string, { edge: THREE.MeshStandardMaterial; back: THREE.MeshStandardMaterial }>();
function pileMaterials(kind: "prompt" | "response", look: Look) {
  const key = `${kind}|${look.theme.name}`;
  let m = pileMats.get(key);
  if (!m) {
    for (const [k, old] of pileMats) if (k.startsWith(kind + "|")) (old.edge.dispose(), old.back.dispose(), pileMats.delete(k));
    m = {
      edge: new THREE.MeshStandardMaterial({ color: kind === "prompt" ? look.theme.prompt.edge : look.theme.response.edge }),
      back: new THREE.MeshStandardMaterial({ map: backTexture(kind), roughness: 0.6 }),
    };
    pileMats.set(key, m);
  }
  return m;
}

/** A deck: one block for the stack plus a slightly skewed top card (4 draws instead of ~28). */
function DeckPile({ pos, kind, count }: { pos: [number, number, number]; kind: "prompt" | "response"; count: number }) {
  const geo = cardGeometry();
  const mats = pileMaterials(kind, useLook());
  const height = Math.max(1, Math.min(14, Math.ceil(count / 8))) * 0.014;
  return (
    <group position={pos} rotation={[-Math.PI / 2, 0, 0]}>
      <mesh geometry={geo.edge} material={mats.edge} position={[0, 0, height / 2 - 0.007]} scale={[1, 1, height / 0.012]} castShadow receiveShadow />
      <group position={[0.012, -0.01, height]} rotation={[0, 0, 0.03]}>
        <mesh geometry={geo.edge} material={mats.edge} castShadow />
        <mesh geometry={geo.face} material={mats.back} position={[0, 0, 0.0065]} />
      </group>
    </group>
  );
}

/** Warm overhead "card-room lamp" lighting shared by the table and the menu. */
export function Lighting({ shadows, mapSize = 2048 }: { shadows: boolean; mapSize?: number }) {
  return (
    <>
      <ambientLight intensity={0.5} color="#fff4e6" />
      <hemisphereLight args={["#fff2df", "#0b1017", 0.55]} />
      <spotLight
        position={[0, 12, 2.5]}
        angle={0.72}
        penumbra={0.75}
        intensity={300}
        decay={2}
        castShadow={shadows}
        shadow-mapSize={[mapSize, mapSize]}
        shadow-bias={-0.0004}
        color="#ffe7c7"
      />
      <directionalLight position={[0, 5, 10]} intensity={0.85} color="#fff8ee" />
    </>
  );
}

/** Where to draw a player's name tag on a submission, in CSS pixels of the table view. */
export interface PileTag {
  index: number;
  x: number;
  y: number;
  width: number;
}

/** Where a player's seat is (in CSS pixels of the table view), and the cards in play to keep clear of. */
export interface Seats {
  spots: { id: string; x: number; y: number }[];
  /** screen rects (x, y, w, h) of the cards held up to you: the prompt, choices, played cards */
  blockers: [number, number, number, number][];
}

export interface TableSceneProps extends Omit<LayoutInput, "aspect" | "hovered" | "submitOrder"> {
  onHandClick: (cardId: string) => void;
  onHandDoubleClick: (cardId: string) => void;
  onJudgeClick: (index: number) => void;
  onJudgeDoubleClick: (index: number) => void;
  /** the card the keyboard or controller cursor is on (it hovers like the pointer, ringed in mustard) */
  pointed?: string | null;
}

// the table's camera, for placing seats without waiting on the scene's own
const seatCam = new THREE.PerspectiveCamera(CAMERA_FOV, 1, 0.1, 100);
seatCam.position.set(...CAM_POS);
const seatPt = new THREE.Vector3();

/**
 * Cards dealt out of a deck together leave it one after another: your hand first, then the prompt
 * choices, then round the seats a card at a time, then the table. (All at once, they'd fly through
 * each other.) Returns when each newly dealt card starts, by key; a card keeps its time while it stays.
 */
function useDeal(specs: CardSpecLite[]): { starts: Map<string, number>; leads: Map<string, string> } {
  const reduce = useSettings((s) => s.reduceMotion);
  const starts = useRef(new Map<string, number>());
  const leads = useRef(new Map<string, string>()); // a seat's packet rides behind its first card
  const known = useRef(new Set<string>());
  const fresh = specs.filter((s) => s.spawn && !s.spawnFromKey && !known.current.has(s.key));
  const keys = new Set(specs.map((s) => s.key));
  for (const k of starts.current.keys()) if (!keys.has(k)) starts.current.delete(k);
  for (const [k, lead] of leads.current) if (!keys.has(k) || !keys.has(lead)) leads.current.delete(k);
  known.current = keys;
  if (fresh.length >= 2 && !reduce) {
    const now = dealClock.ms;
    for (const [key, ms] of dealSlots(fresh.map((f) => f.key))) starts.current.set(key, now + ms);
    const first = new Map<string, string>();
    for (const f of fresh) {
      if (!f.key.startsWith("seat-")) continue;
      const who = f.key.slice(0, f.key.lastIndexOf("-"));
      const lead = first.get(who);
      if (lead) leads.current.set(f.key, lead);
      else first.set(who, f.key);
    }
  }
  return { starts: starts.current, leads: leads.current };
}
type CardSpecLite = { key: string; spawn?: unknown; spawnFromKey?: string };

/**
 * Each deck deals its cards one after another, each far enough behind the last that it's clear of
 * the deck before the next turns out of it (sooner, and they'd turn through each other): the
 * prompt deck its prompts; the answer deck your hand card by card, then each seat's hand as one
 * packet that fans out as it lands. Returns each card's delay in ms.
 */
export function dealSlots(keys: string[]): [string, number][] {
  const out: [string, number][] = [];
  const prompts = keys.filter((k) => k.startsWith("choice-") || k.startsWith("prompt-"));
  const piles = keys.filter((k) => k.startsWith("pile-"));
  const seatKeys = keys.filter((k) => k.startsWith("seat-"));
  const hand = keys.filter((k) => !prompts.includes(k) && !piles.includes(k) && !seatKeys.includes(k));
  const seats = new Map<string, string[]>();
  for (const k of seatKeys) {
    const who = k.slice(0, k.lastIndexOf("-"));
    seats.set(who, [...(seats.get(who) ?? []), k]);
  }
  prompts.forEach((k, n) => out.push([k, n * 190]));
  piles.forEach((k, n) => out.push([k, n * 60]));
  const gap = Math.min(90, Math.max(45, 900 / Math.max(1, hand.length)));
  // each seat's packet well clear of the last before it turns off toward another seat
  const seatGap = Math.min(200, Math.max(120, 1300 / Math.max(1, seats.size)));
  let t = 0;
  for (const k of hand) {
    out.push([k, t]);
    t += gap;
  }
  for (const who of [...seats.keys()].sort()) {
    for (const k of seats.get(who)!) out.push([k, t]); // together: they fly as one packet
    t += seatGap;
  }
  return out;
}

function Cards(props: TableSceneProps & { onTags: (t: PileTag[]) => void; onSeats: (s: Seats) => void }) {
  const size = useThree((s) => s.size);
  const [hovered, setHoveredNow] = useState<string | null>(null);
  // the hand closes up a beat after the pointer leaves a card: it's likely on its way to the next
  const unhover = useRef<ReturnType<typeof setTimeout>>(undefined);
  const setHovered = (key: string | null, left?: string) => {
    clearTimeout(unhover.current);
    if (key) setHoveredNow(key);
    else unhover.current = setTimeout(() => setHoveredNow((h) => (h === left ? null : h)), 90);
  };
  useEffect(() => () => clearTimeout(unhover.current), []);
  const aspect = size.width / Math.max(1, size.height);
  // the others who've played this round, in the order they did: their cards fly from their seat
  const order = useRef<{ round: number; ids: string[] }>({ round: -1, ids: [] });
  if (order.current.round !== props.view.round || props.view.phase !== "submitting") order.current = { round: props.view.round, ids: [] };
  if (props.view.phase === "submitting")
    for (const p of props.view.players) if (p.id !== props.meId && p.submitted && !order.current.ids.includes(p.id)) order.current.ids.push(p.id);
  const hov = props.pointed ?? hovered;
  const specs = computeLayout({ ...props, aspect, hovered: hov, submitOrder: order.current.ids });
  const { starts: startAt, leads } = useDeal(specs);

  // where each seat shows on screen (for the name plates), and the cards held up to you
  const seatIds = seatOrder(props.view.players, props.meId).join(",");
  const blockKey = specs
    .filter((s) => s.pose.space === "camera" && !s.key.startsWith("seat-"))
    .map((s) => `${s.pose.pos.join(",")}:${s.pose.scale}`)
    .join("|");
  useLayoutEffect(() => {
    seatCam.aspect = aspect;
    seatCam.updateProjectionMatrix();
    seatCam.lookAt(0, -0.2, 0.2);
    seatCam.updateMatrixWorld();
    const ids = seatIds ? seatIds.split(",") : [];
    const spots = ids.map((id, i) => {
      seatPt.set(...seatPoint(i, ids.length)).project(seatCam);
      return { id, x: ((seatPt.x + 1) / 2) * size.width, y: ((1 - seatPt.y) / 2) * size.height };
    });
    const tan = Math.tan(((CAMERA_FOV / 2) * Math.PI) / 180);
    const blockers: [number, number, number, number][] = [];
    for (const s of specs) {
      if (s.pose.space !== "camera" || s.key.startsWith("seat-")) continue;
      const sc = s.pose.scale ?? 1;
      const [x, y, z] = s.pose.pos;
      const d = -z;
      const w = ((CARD_W * sc) / (d * tan * aspect)) * (size.width / 2);
      const h = ((CARD_H * sc) / (d * tan)) * (size.height / 2);
      const cx = ((x / (d * tan * aspect) + 1) / 2) * size.width;
      const cy = ((1 - y / (d * tan)) / 2) * size.height;
      blockers.push([cx - w / 2, cy - h / 2, w, h]);
    }
    props.onSeats({ spots, blockers });
  }, [seatIds, size.width, size.height, blockKey]);

  // Played cards get a tag: reactions while judging, plus who played it once the judge picks.
  const { phase } = props.view;
  const showTags = (phase === "judging" || phase === "reveal") && props.view.submissions.some((s) => s.cards);
  const tagKey = showTags ? specs.filter((s) => s.key.startsWith("pile-")).map((s) => `${s.key}:${s.pose.pos.join(",")}:${s.pose.scale}`).join("|") + size.width + "x" + size.height : "";
  useLayoutEffect(() => {
    if (!showTags) return props.onTags([]);
    const tan = Math.tan(((CAMERA_FOV / 2) * Math.PI) / 180);
    const groups = new Map<number, { minX: number; maxX: number; bottom: number; d: number }>();
    for (const s of specs) {
      if (!s.key.startsWith("pile-") || s.pose.space !== "camera") continue;
      const i = Number(s.key.split("-")[2]);
      const sc = s.pose.scale ?? 1;
      const [x, y, z] = s.pose.pos;
      const g = groups.get(i) ?? { minX: Infinity, maxX: -Infinity, bottom: Infinity, d: -z };
      g.minX = Math.min(g.minX, x - (CARD_W * sc) / 2);
      g.maxX = Math.max(g.maxX, x + (CARD_W * sc) / 2);
      g.bottom = Math.min(g.bottom, y - (CARD_H * sc) / 2);
      groups.set(i, g);
    }
    const toPx = (vx: number, d: number) => ((vx / (d * tan * aspect) + 1) / 2) * size.width;
    const toPy = (vy: number, d: number) => ((1 - vy / (d * tan)) / 2) * size.height;
    props.onTags(
      [...groups].map(([index, g]) => ({
        index,
        x: (toPx(g.minX, g.d) + toPx(g.maxX, g.d)) / 2,
        y: toPy(g.bottom, g.d),
        width: toPx(g.maxX, g.d) - toPx(g.minX, g.d),
      })),
    );
  }, [tagKey]);

  const resolve = (key: string): { kind: "hand"; id: string } | { kind: "judge"; index: number } | null => {
    if (key.startsWith("pile-")) return { kind: "judge", index: Number(key.split("-")[2]) };
    // prompt choices reuse the judge handlers (index = which prompt)
    if (key.startsWith("choice-")) return { kind: "judge", index: props.view.promptChoices.findIndex((p) => `choice-${p.id}` === key) };
    if (props.hand.some((c) => c.id === key)) return { kind: "hand", id: key };
    return null;
  };

  // hover the whole submission group when one of its cards is hovered
  const group = (k: string | null | undefined) => (k?.startsWith("pile-") ? k.split("-").slice(0, 3).join("-") : null);
  const hoveredGroup = group(hov);
  const pointedGroup = group(props.pointed);

  return (
    <>
      {specs.map((spec) => (
        <Card3D
          key={spec.key}
          spec={spec}
          startAt={startAt.get(spec.key)}
          leadKey={leads.get(spec.key)}
          hovered={hov === spec.key || (!!hoveredGroup && spec.key.startsWith(hoveredGroup + "-"))}
          pointed={!!props.pointed && (props.pointed === spec.key || (!!pointedGroup && spec.key.startsWith(pointedGroup + "-")))}
          onHover={setHovered}
          onClick={(key) => {
            const r = resolve(key);
            if (r?.kind === "hand") props.onHandClick(r.id);
            else if (r?.kind === "judge") props.onJudgeClick(r.index);
          }}
          onDoubleClick={(key) => {
            const r = resolve(key);
            if (r?.kind === "hand") props.onHandDoubleClick(r.id);
            else if (r?.kind === "judge") props.onJudgeDoubleClick(r.index);
          }}
        />
      ))}
    </>
  );
}

export function TableScene(props: TableSceneProps & { renderTags?: (tags: PileTag[]) => ReactNode; renderSeats?: (seats: Seats) => ReactNode }) {
  const quality = useSettings((s) => s.quality);
  const dpr = useDpr();
  const shadows = useShadows(quality !== "low");
  const [tags, setTags] = useState<PileTag[]>([]);
  const [seats, setSeats] = useState<Seats>({ spots: [], blockers: [] });
  return (
    <>
    <Canvas
      frameloop="demand"
      shadows={shadows ? "percentage" : false}
      dpr={dpr}
      camera={{ fov: CAMERA_FOV, near: 0.1, far: 100, position: [0, 7.4, 7.6] }}
      gl={{ antialias: true }}
      onPointerMissed={() => (document.body.style.cursor = "")}
    >
      <AdaptiveDpr shadows={shadows} />
      <SceneColors />
      <CameraRig />
      <Lighting shadows={shadows} mapSize={quality === "high" ? 2048 : 1024} />
      <Table />
      <DeckPile pos={PROMPT_DECK} kind="prompt" count={props.view.promptsLeft} />
      <DeckPile pos={RESPONSE_DECK} kind="response" count={props.view.responsesLeft} />
      <Cards {...props} onTags={setTags} onSeats={setSeats} />
    </Canvas>
    {props.renderSeats?.(seats)}
    {tags.length > 0 && props.renderTags?.(tags)}
    </>
  );
}
