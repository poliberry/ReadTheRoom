import { useEffect, useMemo, useRef } from "react";
import { useFrame, useThree, type ThreeEvent } from "@react-three/fiber";
import * as THREE from "three";
import { useLook } from "./look";
import { CARD_H, CARD_W, backTexture, cardGeometry, faceKey, faceTexture, releaseFace, retainFace, type CardKind } from "./cardTextures";

export type V3 = [number, number, number];

export interface CardPose {
  space: "camera" | "world";
  pos: V3;
  rot?: V3; // euler, applied in the pose's space
  scale?: number;
  faceUp: boolean;
}

export interface CardSpec {
  key: string;
  kind: CardKind;
  text: string;
  pick?: number;
  pack?: string; // name of the card's pack, printed in the footer
  pose: CardPose;
  spawn?: CardPose; // initial pose when first mounted
  spawnFromKey?: string; // start where another (removed) card last was
  interactive?: boolean;
  hoverLift?: boolean;
  narrow?: boolean; // text wrapped for a fanned hand
  selectedOrder?: number; // 1-based badge
  glow?: string | null;
  dim?: boolean;
}

// last known world transform per key, so re-keyed cards can continue their motion
// (entries are dropped shortly after a card unmounts)
const lastPose = new Map<string, { pos: THREE.Vector3; quat: THREE.Quaternion; scale: number }>();

// Settling thresholds: (0.0012 units)^2 of position, ~0.15 degrees of rotation, 0.1% of scale.
// All well under a pixel at the table's camera distance.
const SETTLE_POS = 1.5e-6;
const SETTLE_ROT = 1e-6;
const SETTLE_SCALE = 1e-3;

const WHITE = new THREE.Color("#fbf8f1");
const MUSTARD = new THREE.Color("#e9b23a");
const colorCache = new Map<string, THREE.Color>();
const toColor = (c: string) => {
  let v = colorCache.get(c);
  if (!v) colorCache.set(c, (v = new THREE.Color(c)));
  return v;
};

const mounted = new Set<string>();
const tmpPos = new THREE.Vector3();
const axis = new THREE.Vector3();

/** How far a card at this rotation and scale reaches below its centre (half its vertical extent). */
function dip(q: THREE.Quaternion, s: number): number {
  const x = Math.abs(axis.set(1, 0, 0).applyQuaternion(q).y);
  const y = Math.abs(axis.set(0, 1, 0).applyQuaternion(q).y);
  return ((x * CARD_W) / 2 + (y * CARD_H) / 2) * s;
}

const axisX = new THREE.Vector3();
const restPos = new THREE.Vector3();
const restQuat = new THREE.Quaternion();
const axisY = new THREE.Vector3();
/**
 * Whatever the motion, no corner goes through the baize or the rail: a card turning near the table
 * (leaving a deck, landing on a pile, swinging up into a seat's fan) is held up by however far its
 * turn reaches below its centre. Returns whether it had to lift the card.
 */
function keepAboveTable(p: THREE.Vector3, q: THREE.Quaternion, s: number): boolean {
  const d = belowTable(p, q, s);
  if (d <= 0) return false;
  p.y += d;
  return true;
}

/** How far a card's lowest corner is down through the baize or the rail (0 when clear). */
function belowTable(p: THREE.Vector3, q: THREE.Quaternion, s: number): number {
  const r = Math.hypot(p.x, p.z);
  if (r > 6.75 || p.y > 2) return 0;
  axisX.set(1, 0, 0).applyQuaternion(q);
  axisY.set(0, 1, 0).applyQuaternion(q);
  const reach = dip(q, s) + 0.006 * s;
  // the rail is a tube of radius 0.2 round r = 6.35, 0.03 up: take the highest surface a corner could be over
  const span = ((Math.abs(axisX.x) + Math.abs(axisX.z)) * CARD_W * s) / 2 + ((Math.abs(axisY.x) + Math.abs(axisY.z)) * CARD_H * s) / 2;
  const near = THREE.MathUtils.clamp(6.35, r - span, r + span);
  const top = Math.abs(near - 6.35) < 0.2 ? 0.03 + Math.sqrt(0.04 - (near - 6.35) ** 2) : 0.005;
  return Math.max(0, top + 0.002 + reach - p.y);
}

/**
 * A seat's hand is dealt as one packet: the first card flies and the others ride with it, each
 * where it will sit in the finished fan relative to the first, closed up while far off and opening
 * out as the packet arrives. They're only ever turned within their own plane and kept a card's
 * thickness apart along it, so however the packet swings they never cross. Riders by leader key.
 */
interface Rider {
  group: THREE.Group;
  rest: THREE.Vector3; // where it will sit
  restQuat: THREE.Quaternion;
  scale: number;
  free: boolean; // landed: settles the last hair on its own
  carried: boolean; // the leader has placed it (till then it waits unseen in the deck)
}
const packets = new Map<string, Set<Rider>>();

/**
 * Game time for dealing, in ms: it advances by the frames drawn (a long one counts as 50ms), not
 * the wall clock, so a slow or hitched frame can't let several cards out of the deck at once.
 */
export const dealClock = { ms: 0, frame: -1 };
export function tickDealClock(frame: number, dt: number) {
  if (dealClock.frame === frame) return;
  dealClock.frame = frame;
  dealClock.ms += Math.min(dt, 0.05) * 1000;
}
const _inv = new THREE.Quaternion();
const _rel = new THREE.Quaternion();
const _turn = new THREE.Quaternion();
const _off = new THREE.Vector3();
const Z = new THREE.Vector3(0, 0, 1);

/** The leader places its riders; returns whether it's still carrying any. */
function carry(riders: Set<Rider>, g: THREE.Group, rest: THREE.Vector3, restQuat: THREE.Quaternion, scale: number): boolean {
  const dist = g.position.distanceTo(rest);
  const p = THREE.MathUtils.smoothstep(1.6 - dist, 0, 1.48); // 0 far off, 1 arriving (within 0.12)
  _inv.copy(restQuat).invert();
  const k = g.scale.x / Math.max(scale, 0.001);
  let lowest = 0;
  let carrying = false;
  for (const r of riders) {
    if (r.free) continue;
    carrying = true;
    _rel.copy(_inv).multiply(r.restQuat);
    axisX.set(1, 0, 0).applyQuaternion(_rel);
    const turn = Math.atan2(axisX.y, axisX.x);
    _off.copy(r.rest).sub(rest).applyQuaternion(_inv);
    _off.set(_off.x * p, _off.y * p, _off.z).multiplyScalar(k).applyQuaternion(g.quaternion);
    r.group.quaternion.copy(g.quaternion).multiply(_turn.setFromAxisAngle(Z, turn * p));
    r.group.position.copy(g.position).add(_off);
    r.group.scale.setScalar((g.scale.x * r.scale) / Math.max(scale, 0.001));
    r.group.visible = g.visible;
    r.carried = true;
    lowest = Math.max(lowest, belowTable(r.group.position, r.group.quaternion, r.group.scale.x));
  }
  // the packet stays up off the table as a whole
  if (lowest > 0) {
    g.position.y += lowest;
    for (const r of riders) if (!r.free) r.group.position.y += lowest;
  }
  if (carrying && p >= 1 && dist < 0.02) for (const r of riders) r.free = true;
  return carrying;
}

/**
 * A card landing flat near the table turns on the way down, and a tilted card reaches lower than
 * a flat one: keep it high enough that its lowest corner clears where it will finally rest.
 */
function clearance(target: THREE.Quaternion, targetPos: THREE.Vector3, current: THREE.Quaternion, scaleNow: number, scaleGoal: number): number {
  if (targetPos.y > 1.5 || Math.abs(axis.set(0, 0, 1).applyQuaternion(target).y) < 0.9) return 0;
  return Math.max(0, dip(current, scaleNow) - dip(target, scaleGoal));
}
const tmpEuler = new THREE.Euler();
const FLIP = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), Math.PI);

function resolvePose(pose: CardPose, camera: THREE.Camera, outPos: THREE.Vector3, outQuat: THREE.Quaternion) {
  outPos.set(...pose.pos);
  tmpEuler.set(...(pose.rot ?? [0, 0, 0]));
  outQuat.setFromEuler(tmpEuler);
  if (pose.space === "camera") {
    camera.updateMatrixWorld();
    outPos.applyMatrix4(camera.matrixWorld);
    outQuat.premultiply(camera.quaternion);
  }
  if (!pose.faceUp) outQuat.multiply(FLIP);
}

const badgeCache = new Map<number, THREE.CanvasTexture>();
/**
 * Sample card art from a sharper mip level than the GPU would pick on its own. Cards are usually
 * drawn a little smaller than their texture (and at an angle), where plain trilinear filtering
 * blurs text; a small negative bias keeps it crisp without visible shimmer.
 */
const MIP_BIAS = -0.6;
function sharpenMap(shader: { fragmentShader: string }) {
  // three expands #include chunks after this hook, so swap the whole map chunk for a biased one
  shader.fragmentShader = shader.fragmentShader.replace(
    "#include <map_fragment>",
    `#ifdef USE_MAP
  diffuseColor *= texture2D( map, vMapUv, ${MIP_BIAS.toFixed(2)} );
#endif`,
  );
}
const sharpKey = () => `sharp${MIP_BIAS}`;

function badgeTexture(n: number) {
  let t = badgeCache.get(n);
  if (t) return t;
  const c = document.createElement("canvas");
  c.width = c.height = 128;
  const ctx = c.getContext("2d")!;
  ctx.fillStyle = "#16130f";
  ctx.beginPath();
  ctx.arc(64, 64, 62, 0, Math.PI * 2);
  ctx.fill();
  ctx.fillStyle = "#e8472b";
  ctx.beginPath();
  ctx.arc(64, 64, 52, 0, Math.PI * 2);
  ctx.fill();
  ctx.fillStyle = "#fbf8f1";
  ctx.font = '900 76px "Archivo Variable", Arial';
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(String(n), 64, 70);
  t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  badgeCache.set(n, t);
  return t;
}

interface Props {
  spec: CardSpec;
  /** when to come out of the deck (performance.now() ms): hidden until then */
  startAt?: number;
  /** dealt in this card's packet: rides with it until it lands */
  leadKey?: string;
  hovered: boolean;
  /** under the keyboard or controller cursor: a mustard ring */
  pointed?: boolean;
  /** the card under the pointer, or null (with the card it left) */
  onHover?: (key: string | null, left?: string) => void;
  onClick?: (key: string, e: ThreeEvent<MouseEvent>) => void;
  onDoubleClick?: (key: string) => void;
}

export function Card3D({ spec, startAt, leadKey, hovered, pointed, onHover, onClick, onDoubleClick }: Props) {
  const group = useRef<THREE.Group>(null);
  const glowMat = useRef<THREE.MeshBasicMaterial>(null);
  const faceMat = useRef<THREE.MeshStandardMaterial>(null);
  const backMat = useRef<THREE.MeshStandardMaterial>(null);
  const initialized = useRef(false);
  const dealtAt = useRef(0); // dealt from a deck: rises off it before it turns
  const wasMoving = useRef(false);
  const camera = useThree((s) => s.camera);
  const invalidate = useThree((s) => s.invalidate);
  const geo = cardGeometry();
  const look = useLook(); // re-render (and re-texture) when the card look changes
  const key = faceKey(spec.kind, spec.text, spec.pick, spec.narrow, spec.pack);
  const face = useMemo(() => faceTexture(spec.kind, spec.text, spec.pick, spec.narrow, spec.pack), [key]);
  useEffect(() => {
    retainFace(key);
    return () => releaseFace(key);
  }, [key]);
  const back = useMemo(() => backTexture(spec.kind), [spec.kind, look.theme]);
  // the red "selected" glow follows the card theme
  const glow = spec.glow === "#e8472b" ? look.theme.glow : spec.glow;
  const targetPos = useRef(new THREE.Vector3());
  const targetQuat = useRef(new THREE.Quaternion());
  const rider = useRef<Rider | null>(null);
  // riding in a leader's packet: it places this card until the packet lands
  useEffect(() => {
    if (!leadKey || !group.current) return;
    const r: Rider = { group: group.current, rest: new THREE.Vector3(), restQuat: new THREE.Quaternion(), scale: 1, free: false, carried: false };
    rider.current = r;
    let set = packets.get(leadKey);
    if (!set) packets.set(leadKey, (set = new Set()));
    set.add(r);
    return () => {
      set.delete(r);
      if (!set.size && packets.get(leadKey) === set) packets.delete(leadKey);
      rider.current = null;
    };
  }, [leadKey]);

  // The table renders on demand: wake it whenever this card's target changes.
  useEffect(() => invalidate());
  useEffect(() => {
    const k = spec.key;
    return () => {
      setTimeout(() => {
        if (!mounted.has(k)) lastPose.delete(k);
      }, 1500);
      mounted.delete(k);
    };
  }, [spec.key]);
  useEffect(() => {
    mounted.add(spec.key);
  }, [spec.key]);

  useFrame((state, dt) => {
    tickDealClock(state.gl.info.render.frame, dt);
    const g = group.current;
    if (!g) return;
    const r = rider.current;
    if (r && !r.free && leadKey && packets.get(leadKey)?.has(r) && mounted.has(leadKey)) {
      resolvePose(spec.pose, camera, r.rest, r.restQuat);
      r.scale = spec.pose.scale ?? 1;
      if (!r.carried) g.visible = false;
      initialized.current = true; // carries on from wherever the packet leaves it
      invalidate();
      return;
    }
    if (r && !r.free) {
      r.free = true; // the leader's gone: fly on alone
      initialized.current = true;
    }
    if (!initialized.current && startAt !== undefined && dealClock.ms < startAt) {
      g.visible = false;
      invalidate();
      return;
    }
    g.visible = true;
    const pose = spec.pose;
    resolvePose(pose, camera, targetPos.current, targetQuat.current);
    let scale = pose.scale ?? 1;
    restPos.copy(targetPos.current);
    restQuat.copy(targetQuat.current);

    // hover lift (towards the camera and up)
    if (hovered && spec.interactive) {
      scale *= spec.hoverLift ? 1.08 : 1.06;
      if (spec.hoverLift) {
        tmpPos.set(0, 0.28, 0.25).applyQuaternion(camera.quaternion);
        targetPos.current.add(tmpPos);
      }
    }

    // dealt off a deck: lift clear of it first, turning slowly, so the next card off it isn't cut through
    const sinceDeal = dealtAt.current ? dealClock.ms - dealtAt.current : Infinity;
    if (sinceDeal < 220) targetPos.current.y += 0.5 * (1 - sinceDeal / 220);

    if (!initialized.current) {
      initialized.current = true;
      if (startAt !== undefined && spec.spawn) dealtAt.current = Math.max(1, dealClock.ms);
      const from = spec.spawnFromKey ? lastPose.get(spec.spawnFromKey) : undefined;
      if (from) {
        g.position.copy(from.pos);
        g.quaternion.copy(from.quat);
        g.scale.setScalar(from.scale);
      } else if (spec.spawn) {
        resolvePose(spec.spawn, camera, g.position, g.quaternion);
        g.scale.setScalar(spec.spawn.scale ?? 1);
      } else {
        g.position.copy(targetPos.current);
        g.quaternion.copy(targetQuat.current);
        g.scale.setScalar(scale);
      }
    }

    targetPos.current.y += clearance(targetQuat.current, targetPos.current, g.quaternion, g.scale.x, scale);

    // The table only renders while something moves, so R3F's delta for the first frame after a
    // pause is the whole idle gap. Start each animation with one normal frame's step instead of a
    // jump; once moving, follow real time (up to 1/4s) so slow machines don't play in slow motion.
    const step = wasMoving.current ? Math.min(dt, 0.25) : Math.min(dt, 1 / 60);
    const k = 1 - Math.exp(-9 * step);
    let moving = false;
    // settle once the remaining motion is well under a pixel, rather than rendering invisible frames
    if (g.position.distanceToSquared(targetPos.current) > SETTLE_POS) {
      g.position.lerp(targetPos.current, k);
      moving = true;
    } else g.position.copy(targetPos.current);
    if (1 - Math.abs(g.quaternion.dot(targetQuat.current)) > SETTLE_ROT) {
      g.quaternion.slerp(targetQuat.current, sinceDeal < 120 ? k * 0.35 : k);
      moving = true;
    } else g.quaternion.copy(targetQuat.current);
    if (Math.abs(g.scale.x - scale) > SETTLE_SCALE) {
      g.scale.setScalar(THREE.MathUtils.lerp(g.scale.x, scale, k));
      moving = true;
    } else g.scale.setScalar(scale);

    if (keepAboveTable(g.position, g.quaternion, g.scale.x)) moving = true;
    const riders = packets.get(spec.key);
    if (riders && carry(riders, g, restPos, restQuat, scale)) moving = true;

    const dimTarget = spec.dim ? 0.45 : 1;
    for (const m of [faceMat.current, backMat.current]) {
      if (m && m.color.r !== dimTarget) {
        const c = Math.abs(m.color.r - dimTarget) < 0.003 ? dimTarget : THREE.MathUtils.lerp(m.color.r, dimTarget, k);
        m.color.setRGB(c, c, c);
        moving = true;
      }
    }
    const gm = glowMat.current;
    if (gm) {
      const want = glow ? 0.95 : pointed ? 0.9 : hovered && spec.interactive ? 0.35 : 0;
      if (gm.opacity !== want) {
        gm.opacity = Math.abs(gm.opacity - want) < 0.004 ? want : THREE.MathUtils.lerp(gm.opacity, want, k);
        moving = true;
      }
      gm.visible = gm.opacity > 0.01;
      gm.color.copy(glow ? toColor(glow) : pointed ? MUSTARD : WHITE);
    }
    wasMoving.current = moving;
    if (moving) invalidate();

    let lp = lastPose.get(spec.key);
    if (!lp) {
      lp = { pos: new THREE.Vector3(), quat: new THREE.Quaternion(), scale: 1 };
      lastPose.set(spec.key, lp);
    }
    lp.pos.copy(g.position);
    lp.quat.copy(g.quaternion);
    lp.scale = g.scale.x;
  });

  const handlers = spec.interactive
    ? {
        onPointerOver: (e: ThreeEvent<PointerEvent>) => {
          e.stopPropagation();
          onHover?.(spec.key);
          document.body.style.cursor = "pointer";
        },
        onPointerOut: () => {
          onHover?.(null, spec.key);
          document.body.style.cursor = "";
        },
        onClick: (e: ThreeEvent<MouseEvent>) => {
          e.stopPropagation();
          onClick?.(spec.key, e);
        },
        onDoubleClick: (e: ThreeEvent<MouseEvent>) => {
          e.stopPropagation();
          onDoubleClick?.(spec.key);
        },
      }
    : {};

  const edgeColor = spec.kind === "prompt" ? look.theme.prompt.edge : look.theme.response.edge;

  return (
    <group ref={group} {...handlers}>
      {/* glow / selection halo */}
      <mesh geometry={geo.face} position={[0, 0, -0.012]} scale={[1.09, 1.07, 1]}>
        <meshBasicMaterial ref={glowMat} transparent opacity={0} depthWrite={false} toneMapped={false} />
      </mesh>
      <mesh geometry={geo.edge} castShadow={spec.pose.space === "world"} receiveShadow>
        <meshStandardMaterial color={edgeColor} roughness={0.8} />
      </mesh>
      <mesh geometry={geo.face} position={[0, 0, 0.0065]}>
        <meshStandardMaterial ref={faceMat} map={face} roughness={0.55} metalness={0} onBeforeCompile={sharpenMap} customProgramCacheKey={sharpKey} />
      </mesh>
      <mesh geometry={geo.face} position={[0, 0, -0.0065]} rotation={[0, Math.PI, 0]}>
        <meshStandardMaterial ref={backMat} map={back} roughness={0.55} metalness={0} onBeforeCompile={sharpenMap} customProgramCacheKey={sharpKey} />
      </mesh>
      {spec.selectedOrder ? (
        <mesh position={[0.36, 0.56, 0.02]}>
          <circleGeometry args={[0.13, 32]} />
          <meshBasicMaterial map={badgeTexture(spec.selectedOrder)} toneMapped={false} />
        </mesh>
      ) : null}
    </group>
  );
}
