import { useEffect } from "react";
import { create } from "zustand";
import { sfx } from "./sound";

// Easter egg: try to make a card that just says "67" and the game says no.
const useNope = create<{ n: number }>(() => ({ n: 0 }));

/** True for "67", "6 7", "6-7", "six seven", "67!!" and friends. */
export function isSixSeven(text: string) {
  const t = text.toLowerCase().replace(/[^a-z0-9]/g, "");
  return t === "67" || t === "sixseven" || t === "sixtyseven";
}

/** Returns true (and says NO.) when the card shouldn't be made. */
export function nope(text: string) {
  if (!isSixSeven(text)) return false;
  useNope.setState((s) => ({ n: s.n + 1 }));
  return true;
}

export function NopeOverlay() {
  const n = useNope((s) => s.n);
  useEffect(() => {
    if (!n) return;
    sfx.denied();
    const t = setTimeout(() => useNope.setState({ n: 0 }), 2400);
    return () => clearTimeout(t);
  }, [n]);
  if (!n) return null;
  return (
    <div className="nope" key={n} onClick={() => useNope.setState({ n: 0 })} role="alert">
      <span>NO.</span>
    </div>
  );
}
