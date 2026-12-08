import { useMemo } from "react";
import { Canvas, useFrame, useThree } from "@react-three/fiber";
import { BUNDLED_PACKS } from "../lib/packs";
import { qualityDpr, useSettings } from "../lib/settings";
import { backTexture, cardGeometry, faceTexture } from "./cardTextures";
import { feltTexture, Lighting } from "./TableScene";

interface Scatter {
  kind: "prompt" | "response";
  faceUp: boolean;
  text: string;
  pick: number;
  x: number;
  z: number;
  y: number;
  yaw: number;
}

function LyingCard({ c }: { c: Scatter }) {
  const geo = cardGeometry();
  const face = useMemo(() => faceTexture(c.kind, c.text, c.pick), [c]);
  const back = backTexture(c.kind);
  return (
    <group position={[c.x, c.y, c.z]} rotation={[-Math.PI / 2, 0, c.yaw]}>
      <group rotation={[0, c.faceUp ? 0 : Math.PI, 0]}>
        <mesh geometry={geo.edge} castShadow receiveShadow>
          <meshStandardMaterial color={c.kind === "prompt" ? "#b8361f" : "#e4dccb"} />
        </mesh>
        <mesh geometry={geo.face} position={[0, 0, 0.0065]}>
          <meshStandardMaterial map={face} roughness={0.6} />
        </mesh>
        <mesh geometry={geo.face} position={[0, 0, -0.0065]} rotation={[0, Math.PI, 0]}>
          <meshStandardMaterial map={back} roughness={0.6} />
        </mesh>
      </group>
    </group>
  );
}

function Drift() {
  const { camera } = useThree();
  const reduce = useSettings((s) => s.reduceMotion);
  useFrame(({ clock }) => {
    const t = reduce ? 0 : clock.elapsedTime * 0.05;
    camera.position.set(Math.sin(t) * 0.8 + 1.4, 9.5, 3.2 + Math.cos(t * 0.8) * 0.5);
    camera.lookAt(1.4 + Math.sin(t) * 0.3, 0, 0);
  });
  return null;
}

/** A messy card table seen from above, used behind the menus. */
export function MenuBackdrop() {
  const quality = useSettings((s) => s.quality);
  const felt = useMemo(feltTexture, []);
  const cards = useMemo<Scatter[]>(() => {
    const pack = BUNDLED_PACKS[0];
    const out: Scatter[] = [];
    let seed = 7;
    const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
    // a loose cluster on the right side of the table, leaving the left free for the menu
    for (let i = 0; i < 22; i++) {
      const prompt = i % 4 === 0;
      const p = pack.prompts[Math.floor(rnd() * pack.prompts.length)];
      const ang = rnd() * Math.PI * 2;
      const rad = 0.6 + rnd() * 3.6;
      out.push({
        kind: prompt ? "prompt" : "response",
        faceUp: rnd() > 0.3,
        text: prompt ? p.text : pack.responses[Math.floor(rnd() * pack.responses.length)],
        pick: prompt ? p.pick : 1,
        x: 3.2 + Math.cos(ang) * rad * 1.2,
        z: Math.sin(ang) * rad * 0.8,
        y: 0.02 + i * 0.004,
        yaw: (rnd() - 0.5) * 1.6,
      });
    }
    return out;
  }, []);
  return (
    <div className="backdrop">
      <Canvas shadows={quality !== "low" ? "percentage" : false} dpr={qualityDpr(quality)} camera={{ fov: 42, position: [1.4, 9.5, 3.2] }}>
        <color attach="background" args={["#0b1017"]} />
        <Drift />
        <Lighting shadows={quality !== "low"} />
        <mesh rotation={[-Math.PI / 2, 0, 0]} receiveShadow>
          <planeGeometry args={[26, 26]} />
          <meshStandardMaterial map={felt} roughness={0.96} />
        </mesh>
        {cards.map((c, i) => (
          <LyingCard key={i} c={c} />
        ))}
      </Canvas>
    </div>
  );
}

// re-export for tree-shaking friendliness
