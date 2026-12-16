import { useEffect } from "react";

// During a game the bottom of the screen is taken, so toasts drop in at the top centre.
export function useToastsAtTop() {
  useEffect(() => {
    const root = document.documentElement;
    root.style.setProperty("--toast-top", "22px");
    root.style.setProperty("--toast-bottom", "auto");
    root.style.setProperty("--toast-max", "400px"); // between the buttons along the top
    return () => {
      root.style.removeProperty("--toast-top");
      root.style.removeProperty("--toast-bottom");
      root.style.removeProperty("--toast-max");
    };
  }, []);
}
