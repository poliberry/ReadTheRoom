// Listen to a sound yourself (one at a time), at the sound effects volume or the music volume.
import { useEffect, useState } from "react";
import { useSettings } from "../lib/settings";

let current: { audio: HTMLAudioElement; key: string | number; stop: () => void } | null = null;

export function stopPreview() {
  current?.stop();
}

export function usePreview(volume: "sfx" | "music" = "sfx") {
  const [playing, setPlaying] = useState<string | number | null>(null);
  useEffect(() => () => {
    if (current && playing !== null && current.key === playing) current.stop();
  }, []);
  const toggle = (key: string | number, url: string, maxSeconds?: number) => {
    if (current?.key === key && playing === key) return current.stop();
    current?.stop();
    const s = useSettings.getState();
    const a = new Audio(url);
    a.volume = s.muted ? 0 : Math.max(0, Math.min(1, s.volume * (volume === "music" ? s.musicVolume : s.sfxVolume)));
    let timer = 0;
    const stop = () => {
      a.pause();
      window.clearTimeout(timer);
      if (current?.audio === a) current = null;
      setPlaying((k) => (k === key ? null : k));
    };
    a.onended = stop;
    a.onerror = stop;
    if (maxSeconds) timer = window.setTimeout(stop, maxSeconds * 1000 + 300);
    current = { audio: a, key, stop };
    setPlaying(key);
    a.play().catch(stop);
  };
  return { playing, toggle, stop: () => current?.stop() };
}
