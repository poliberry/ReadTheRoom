import { useEffect, useMemo, useState } from "react";
import { Canvas, useThree } from "@react-three/fiber";
import * as THREE from "three";
import { qualityDpr, useSettings } from "../lib/settings";
import { Card3D } from "./Card3D";
import { backTexture, cardGeometry } from "./cardTextures";
import { CAMERA_FOV, computeLayout, PROMPT_DECK, RESPONSE_DECK, type LayoutInput } from "./layout";

function CameraRig() {
  const { camera } = useThree();
  useEffect(() => {
    camera.position.set(0, 7.4, 7.6);
    camera.lookAt(0, -0.2, 0.2);
    camera.updateMatrixWorld();
  }, [camera]);
  return null;
}

/** Navy baize with a soft lamp falloff and fibre noise. */
export function feltTexture() {
  const size = 1024;
  const c = document.createElement("canvas");
  c.width = c.height = size;
  const ctx = c.getContext("2d")!;
  const g = ctx.createRadialGradient(size / 2, size / 2, 40, size / 2, size / 2, size / 2);
  g.addColorStop(0, "#2a3c52");
  g.addColorStop(0.65, "#1d2b3c");
  g.addColorStop(1, "#141e2a");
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
  ctx.strokeStyle = "rgba(243, 237, 226, 0.07)";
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
  const felt = useMemo(feltTexture, []);
  return (
    <group>
      <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, -1.2, 0]} receiveShadow>
        <planeGeometry args={[80, 80]} />
        <meshStandardMaterial color="#0b1017" roughness={1} />
      </mesh>
      {/* walnut body */}
      <mesh position={[0, -0.28, 0]} receiveShadow castShadow>
        <cylinderGeometry args={[6.7, 6.5, 0.52, 96]} />
        <meshStandardMaterial color="#3b2418" roughness={0.55} metalness={0.05} />
      </mesh>
      <mesh position={[0, 0.005, 0]} rotation={[-Math.PI / 2, 0, 0]} receiveShadow>
        <circleGeometry args={[6.15, 96]} />
        <meshStandardMaterial map={felt} roughness={0.96} />
      </mesh>
      {/* padded rail */}
      <mesh position={[0, 0.03, 0]} rotation={[-Math.PI / 2, 0, 0]} castShadow>
        <torusGeometry args={[6.35, 0.2, 20, 128]} />
        <meshStandardMaterial color="#5a3422" roughness={0.38} metalness={0.08} />
      </mesh>
    </group>
  );
}

function DeckPile({ pos, kind, count }: { pos: [number, number, number]; kind: "prompt" | "response"; count: number }) {
  const geo = cardGeometry();
  const back = backTexture(kind);
  const layers = Math.max(1, Math.min(14, Math.ceil(count / 8)));
  return (
    <group position={pos}>
      {Array.from({ length: layers }).map((_, i) => (
        <group key={i} position={[Math.sin(i * 1.7) * 0.012, i * 0.014, Math.cos(i * 2.3) * 0.012]} rotation={[-Math.PI / 2, 0, Math.sin(i) * 0.03]}>
          <mesh geometry={geo.edge} castShadow receiveShadow>
            <meshStandardMaterial color={kind === "prompt" ? "#b8361f" : "#e4dccb"} />
          </mesh>
          <mesh geometry={geo.face} position={[0, 0, 0.0065]}>
            <meshStandardMaterial map={back} roughness={0.6} />
          </mesh>
        </group>
      ))}
    </group>
  );
}

/** Warm overhead "card-room lamp" lighting shared by the table and the menu. */
export function Lighting({ shadows }: { shadows: boolean }) {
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
        shadow-mapSize={[2048, 2048]}
        shadow-bias={-0.0004}
        color="#ffe7c7"
      />
      <directionalLight position={[0, 5, 10]} intensity={0.85} color="#fff8ee" />
    </>
  );
}

export interface TableSceneProps extends Omit<LayoutInput, "aspect"> {
  onHandClick: (cardId: string) => void;
  onHandDoubleClick: (cardId: string) => void;
  onJudgeClick: (index: number) => void;
  onJudgeDoubleClick: (index: number) => void;
}

function Cards(props: TableSceneProps) {
  const { size } = useThree();
  const [hovered, setHovered] = useState<string | null>(null);
  const specs = computeLayout({ ...props, aspect: size.width / Math.max(1, size.height) });

  const resolve = (key: string): { kind: "hand"; id: string } | { kind: "judge"; index: number } | null => {
    if (key.startsWith("pile-")) return { kind: "judge", index: Number(key.split("-")[2]) };
    if (props.hand.some((c) => c.id === key)) return { kind: "hand", id: key };
    return null;
  };

  // hover the whole submission group when one of its cards is hovered
  const hoveredGroup = hovered?.startsWith("pile-") ? hovered.split("-").slice(0, 3).join("-") : null;

  return (
    <>
      {specs.map((spec) => (
        <Card3D
          key={spec.key}
          spec={spec}
          hovered={hovered === spec.key || (!!hoveredGroup && spec.key.startsWith(hoveredGroup + "-"))}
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

export function TableScene(props: TableSceneProps) {
  const quality = useSettings((s) => s.quality);
  const shadows = quality !== "low";
  return (
    <Canvas
      shadows={shadows ? "percentage" : false}
      dpr={qualityDpr(quality)}
      camera={{ fov: CAMERA_FOV, near: 0.1, far: 100, position: [0, 7.4, 7.6] }}
      gl={{ antialias: quality !== "low" }}
      onPointerMissed={() => (document.body.style.cursor = "")}
    >
      <color attach="background" args={["#0b1017"]} />
      <fog attach="fog" args={["#0b1017", 13, 28]} />
      <CameraRig />
      <Lighting shadows={shadows} />
      <Table />
      <DeckPile pos={PROMPT_DECK} kind="prompt" count={props.view.promptsLeft} />
      <DeckPile pos={RESPONSE_DECK} kind="response" count={props.view.responsesLeft} />
      <Cards {...props} />
    </Canvas>
  );
}
