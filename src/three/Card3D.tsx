import { useMemo, useRef } from "react";
import { useFrame, useThree, type ThreeEvent } from "@react-three/fiber";
import * as THREE from "three";
import { backTexture, cardGeometry, faceTexture, type CardKind } from "./cardTextures";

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
const lastPose = new Map<string, { pos: THREE.Vector3; quat: THREE.Quaternion; scale: number }>();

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
  onHover?: (key: string | null) => void;
  onClick?: (key: string, e: ThreeEvent<MouseEvent>) => void;
  onDoubleClick?: (key: string) => void;
}

export function Card3D({ spec, hovered, onHover, onClick, onDoubleClick }: Props) {
  const group = useRef<THREE.Group>(null);
  const glowMat = useRef<THREE.MeshBasicMaterial>(null);
  const faceMat = useRef<THREE.MeshStandardMaterial>(null);
  const backMat = useRef<THREE.MeshStandardMaterial>(null);
  const initialized = useRef(false);
  const { camera } = useThree();
  const geo = cardGeometry();
  const face = useMemo(() => faceTexture(spec.kind, spec.text, spec.pick, spec.narrow), [spec.kind, spec.text, spec.pick, spec.narrow]);
  const back = useMemo(() => backTexture(spec.kind), [spec.kind]);
  const targetPos = useRef(new THREE.Vector3());
  const targetQuat = useRef(new THREE.Quaternion());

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

    const k = 1 - Math.exp(-9 * Math.min(dt, 0.1));
    g.position.lerp(targetPos.current, k);
    g.quaternion.slerp(targetQuat.current, k);
    const s = THREE.MathUtils.lerp(g.scale.x, scale, k);
    g.scale.setScalar(s);

    const dimTarget = spec.dim ? 0.45 : 1;
    for (const m of [faceMat.current, backMat.current]) {
      if (m) {
        const c = THREE.MathUtils.lerp(m.color.r, dimTarget, k);
        m.color.setRGB(c, c, c);
      }
    }
    if (glowMat.current) {
      const want = spec.glow ? 0.95 : hovered && spec.interactive ? 0.35 : 0;
      glowMat.current.opacity = THREE.MathUtils.lerp(glowMat.current.opacity, want, k);
      glowMat.current.visible = glowMat.current.opacity > 0.01;
      if (spec.glow) glowMat.current.color.set(spec.glow);
      else glowMat.current.color.set("#fbf8f1");
    }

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
          onHover?.(null);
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

  const edgeColor = spec.kind === "prompt" ? "#b8361f" : "#e4dccb";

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
        <meshStandardMaterial ref={faceMat} map={face} roughness={0.55} metalness={0} />
      </mesh>
      <mesh geometry={geo.face} position={[0, 0, -0.0065]} rotation={[0, Math.PI, 0]}>
        <meshStandardMaterial ref={backMat} map={back} roughness={0.55} metalness={0} />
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
