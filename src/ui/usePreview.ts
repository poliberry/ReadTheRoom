// Listen to a sound yourself (one at a time), at the sound effects volume or the music volume.
// Through Web Audio, like the room's music packs (see webClip.ts).
import { useEffect, useState } from "react";
import { playAny, type Bus, type Playing } from "./webClip";

let current: { key: string | number; stop: () => void } | null = null;

export function stopPreview() {
  current?.stop();
}

export function usePreview(bus: Bus = "sfx") {
  const [playing, setPlaying] = useState<string | number | null>(null);
  useEffect(
    () => () => {
      if (current && playing !== null && current.key === playing) current.stop();
    },
    [],
  );
  const toggle = (key: string | number, url: string, maxSeconds?: number) => {
    if (current?.key === key && playing === key) return current.stop();
    current?.stop();
    let sound: Playing | null = null;
    let stopped = false;
    const me = {
      key,
      stop: () => {
        stopped = true;
        sound?.stop();
        if (current === me) current = null;
        setPlaying((k) => (k === key ? null : k));
      },
    };
    current = me;
    setPlaying(key);
    playAny(url, { bus, maxSeconds, keep: bus === "sfx", onEnded: me.stop }).then(
      (s) => {
        if (stopped) s?.stop();
        else if (!s) me.stop();
        else sound = s;
      },
      () => me.stop(),
    );
  };
  return { playing, toggle, stop: () => current?.stop() };
}
