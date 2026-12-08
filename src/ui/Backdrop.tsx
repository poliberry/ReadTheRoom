import { lazy, Suspense } from "react";

// One menu backdrop for the whole app: it stays mounted while you move between menus,
// so the 3D table isn't torn down and rebuilt on every screen change.
const MenuBackdrop = lazy(() => import("../three/MenuBackdrop").then((m) => ({ default: m.MenuBackdrop })));

/** `active` is false during a game: the backdrop then stays mounted but hidden and stops rendering,
 *  so going back to the menus doesn't rebuild its WebGL context, shaders and textures. */
export function Backdrop({ active = true }: { active?: boolean }) {
  return (
    <div className={`backdrop-layer ${active ? "" : "off"}`} aria-hidden>
      <Suspense fallback={null}>
        <MenuBackdrop active={active} />
      </Suspense>
    </div>
  );
}

/** Put this first in a menu screen to show the shared backdrop behind it. */
export function BackdropSlot() {
  return <i className="backdrop-slot" hidden />;
}
