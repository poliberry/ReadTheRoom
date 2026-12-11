import { useEffect, useMemo } from "react";
import { AdaptiveDpr, useDpr, useShadows } from "./adaptiveDpr";
import { Canvas, useFrame, useThree } from "@react-three/fiber";
import base from "../../shared/packs/base.json";
import { useSettings } from "../lib/settings";
import { useUI } from "../lib/ui";
import { backTexture, cardGeometry, faceKey, faceTexture, releaseFace, retainFace } from "./cardTextures";
import { feltTexture, Lighting } from "./TableScene";
import { useLook } from "./look";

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
  const look = useLook();
  const k = faceKey(c.kind, c.text, c.pick);
  const face = useMemo(() => faceTexture(c.kind, c.text, c.pick), [k]);
  useEffect(() => {
    retainFace(k);
    return () => releaseFace(k);
  }, [k]);
  const back = useMemo(() => backTexture(c.kind), [c.kind, look.theme]);
  return (
    <group position={[c.x, c.y, c.z]} rotation={[-Math.PI / 2, 0, c.yaw]}>
      <group rotation={[0, c.faceUp ? 0 : Math.PI, 0]}>
        <mesh geometry={geo.edge} castShadow receiveShadow>
          <meshStandardMaterial color={c.kind === "prompt" ? look.theme.prompt.edge : look.theme.response.edge} />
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

const FPS = 30;

/** Slow camera drift. The scene renders on demand at 30fps, and stops while the window is
 *  hidden, a menu panel covers it, or motion is reduced. The shadows never change, so the
 *  shadow map is drawn once. */
function Drift({ active }: { active: boolean }) {
  const camera = useThree((s) => s.camera);
  const gl = useThree((s) => s.gl);
  const invalidate = useThree((s) => s.invalidate);
  const reduce = useSettings((s) => s.reduceMotion);
  const covered = useUI((s) => s.overlay !== null);
  useEffect(() => {
    gl.shadowMap.autoUpdate = false;
    gl.shadowMap.needsUpdate = true;
    invalidate();
  }, [gl]);
  useEffect(() => {
    if (!active) return;
    invalidate();
    if (reduce || covered) return;
    let raf = 0;
    let last = 0;
    const tick = (now: number) => {
      raf = requestAnimationFrame(tick);
      if (now - last < 1000 / FPS - 2 || document.hidden) return;
      last = now;
      invalidate();
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [reduce, covered, active]);
  useFrame(({ clock }) => {
    const t = reduce ? 0 : clock.elapsedTime * 0.05;
    camera.position.set(Math.sin(t) * 0.8 + 1.4, 9.5, 3.2 + Math.cos(t * 0.8) * 0.5);
    camera.lookAt(1.4 + Math.sin(t) * 0.3, 0, 0);
  });
  return null;
}

/** A messy card table seen from above, used behind the menus. */
export function MenuBackdrop({ active = true }: { active?: boolean }) {
  const quality = useSettings((s) => s.quality);
  const dpr = useDpr();
  const table = useLook((l) => l.table);
  const felt = feltTexture(table);
  const cards = useMemo<Scatter[]>(() => {
    const pack = base;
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
        y: 0.02 + i * 0.014, // a card's thickness apart, so overlapping cards lie on each other rather than cut through
        yaw: (rnd() - 0.5) * 1.6,
      });
    }
    return out;
  }, []);
  const shadows = useShadows(quality !== "low");
  return (
    <div className="backdrop">
      <Canvas
        frameloop={active ? "demand" : "never"}
        shadows={shadows ? "percentage" : false}
        dpr={dpr}
        camera={{ fov: 42, position: [1.4, 9.5, 3.2] }}
        gl={{ antialias: true, powerPreference: "low-power" }}
      >
        <color attach="background" args={[table.bg]} />
        <Drift active={active} />
        <AdaptiveDpr targetMs={1000 / FPS} shadows={shadows} />
        <Lighting shadows={shadows} mapSize={quality === "high" ? 2048 : 1024} />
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

