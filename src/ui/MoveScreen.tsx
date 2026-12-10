import { move, stayHere, useMove } from "../lib/move";
import { Icon } from "./icons";
import { Wordmark } from "./common";

const RELEASES = "https://github.com/poliberry/ReadTheRoom/releases";

/** Over everything while the old desktop app moves itself to the new one (src/lib/move.ts). */
export function MoveScreen() {
  const m = useMove();
  if (m.status === "off") return null;

  const pct = Math.round(m.progress * 100);
  const mb = m.size ? ` (${Math.round(m.size / 1_000_000)} MB)` : "";
  let title = "Moving to the new app";
  let sub = `Downloading Read The Room ${m.version ?? ""}${mb}.`;
  let line = pct ? `${pct}%` : "Starting…";
  if (m.phase === "check") line = "Checking the download…";
  if (m.phase === "install") line = "Opening the new app…";
  if (m.status === "error") {
    title = "Couldn't move to the new app";
    sub = m.error ?? "Something went wrong.";
  }

  return (
    <div className="move-screen" role="dialog" aria-modal="true" aria-labelledby="move-title">
      <Wordmark size={56} />
      <div className="move-card">
        <div className="update-icon">
          <Icon name={m.status === "error" ? "refresh" : "download"} size={22} />
        </div>
        <div className="grow" style={{ minWidth: 0 }}>
          <div className="update-title" id="move-title">
            {title}
          </div>
          <div className="update-sub">{sub}</div>
          {m.status === "moving" ? (
            <>
              <div className="update-bar">
                <span style={{ width: `${m.phase === "download" || m.phase === "start" ? Math.max(4, pct) : 100}%` }} />
              </div>
              <div className="update-sub">{line}</div>
              <p className="move-note">
                The desktop game has a new app. It goes where this one is, so your shortcuts still work, and your sign-in
                and settings come with you.
              </p>
            </>
          ) : (
            <div className="row" style={{ gap: 8, marginTop: 12, flexWrap: "wrap" }}>
              <button className="btn primary sm" onClick={move}>
                Try again
              </button>
              <a className="btn sm" href={m.version ? `${RELEASES}/tag/v${m.version}-stable` : RELEASES} target="_blank" rel="noreferrer">
                Download it yourself
              </a>
              <button className="btn sm" onClick={stayHere}>
                Keep playing here
              </button>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
