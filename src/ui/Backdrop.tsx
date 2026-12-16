import { lazy, Suspense } from "react";

// One shared menu backdrop, kept mounted between screens so the 3D table is not rebuilt.
const MenuBackdrop = lazy(() => import("../three/MenuBackdrop").then((m) => ({ default: m.MenuBackdrop })));

/** `active` is false during a game: the backdrop stays mounted but hidden and stops rendering. */
export function Backdrop({ active = true }: { active?: boolean }) {
  return (
    <div className={`backdrop-layer ${active ? "" : "off"}`} aria-hidden>
      <Suspense fallback={null}>
        <MenuBackdrop active={active} />
      </Suspense>
    </div>
  );
}

export function BackdropSlot() {
  return <i className="backdrop-slot" hidden />;
}
