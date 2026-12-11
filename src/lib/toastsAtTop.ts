import { useEffect } from "react";

/**
 * During a game the bottom of the screen holds your hand, the banner and the reveal, and the
 * played cards sit in the middle: toasts drop in at the top centre instead, between the buttons.
 */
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
