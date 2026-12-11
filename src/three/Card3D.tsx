import { useEffect, useMemo, useRef } from "react";
import { useFrame, useThree, type ThreeEvent } from "@react-three/fiber";
import * as THREE from "three";
import { useLook } from "./look";
import { backTexture, cardGeometry, faceKey, faceTexture, releaseFace, retainFace, type CardKind } from "./cardTextures";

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
const colorCache = new Map<string, THREE.Color>();
const toColor = (c: string) => {
  let v = colorCache.get(c);
  if (!v) colorCache.set(c, (v = new THREE.Color(c)));
  return v;
};

const mounted = new Set<string>();
const tmpPos = new THREE.Vector3();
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
  hovered: boolean;
  /** the card under the pointer, or null (with the card it left) */
  onHover?: (key: string | null, left?: string) => void;
  onClick?: (key: string, e: ThreeEvent<MouseEvent>) => void;
  onDoubleClick?: (key: string) => void;
}

export function Card3D({ spec, hovered, onHover, onClick, onDoubleClick }: Props) {
  const group = useRef<THREE.Group>(null);
  const glowMat = useRef<THREE.MeshBasicMaterial>(null);
  const faceMat = useRef<THREE.MeshStandardMaterial>(null);
  const backMat = useRef<THREE.MeshStandardMaterial>(null);
  const initialized = useRef(false);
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

  useFrame((_, dt) => {
    const g = group.current;
    if (!g) return;
    const pose = spec.pose;
    resolvePose(pose, camera, targetPos.current, targetQuat.current);
    let scale = pose.scale ?? 1;

    // hover lift (towards the camera and up)
    if (hovered && spec.interactive) {
      scale *= spec.hoverLift ? 1.08 : 1.06;
      if (spec.hoverLift) {
        tmpPos.set(0, 0.28, 0.25).applyQuaternion(camera.quaternion);
        targetPos.current.add(tmpPos);
      }
    }

    if (!initialized.current) {
      initialized.current = true;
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
      g.quaternion.slerp(targetQuat.current, k);
      moving = true;
    } else g.quaternion.copy(targetQuat.current);
    if (Math.abs(g.scale.x - scale) > SETTLE_SCALE) {
      g.scale.setScalar(THREE.MathUtils.lerp(g.scale.x, scale, k));
      moving = true;
    } else g.scale.setScalar(scale);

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
      const want = glow ? 0.95 : hovered && spec.interactive ? 0.35 : 0;
      if (gm.opacity !== want) {
        gm.opacity = Math.abs(gm.opacity - want) < 0.004 ? want : THREE.MathUtils.lerp(gm.opacity, want, k);
        moving = true;
      }
      gm.visible = gm.opacity > 0.01;
      gm.color.copy(glow ? toColor(glow) : WHITE);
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
