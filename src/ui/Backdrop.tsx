import { lazy, Suspense } from "react";

// One menu backdrop for the whole app: it stays mounted while you move between menus,
// so the 3D table isn't torn down and rebuilt on every screen change.
const MenuBackdrop = lazy(() => import("../three/MenuBackdrop").then((m) => ({ default: m.MenuBackdrop })));

export function Backdrop() {
  return (
    <div className="backdrop-layer" aria-hidden>
      <Suspense fallback={null}>
        <MenuBackdrop />
      </Suspense>
    </div>
  );
}

/** Put this first in a menu screen to show the shared backdrop behind it. */
export function BackdropSlot() {
  return <i className="backdrop-slot" hidden />;
}
