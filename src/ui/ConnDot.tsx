/** The connection, as one dot: green when live (pushed updates), amber while syncing (polling),
 *  red and pulsing while reconnecting. Hover (or a screen reader) gives the words. */
export function ConnDot({ state }: { state: "live" | "polling" | "reconnecting" | string }) {
  const label =
    state === "live" ? "Live: moves arrive as they happen" : state === "reconnecting" ? "Reconnecting…" : "Syncing: checking for moves every few seconds";
  const kind = state === "live" ? "live" : state === "reconnecting" ? "reconnecting" : "syncing";
  return <span className={`conn-dot ${kind}`} title={label} role="status" aria-label={label} />;
}
