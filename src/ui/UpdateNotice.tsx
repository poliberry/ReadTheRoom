import { dismissUpdate, download, installAndRestart, useUpdates } from "../lib/updater";
import { Icon } from "./icons";

/** Bottom-left card for an available / downloading / ready update. */
export function UpdateNotice() {
  const u = useUpdates();
  const show = !u.dismissed && (u.status === "available" || u.status === "downloading" || u.status === "ready" || u.status === "installing");
  if (!show) return null;

  const pct = Math.round(u.progress * 100);
  let title = `Version ${u.version} is out`;
  let sub = "Download it now, or it'll wait until you're ready.";
  if (u.status === "downloading") {
    title = `Downloading ${u.version}`;
    sub = pct ? `${pct}%` : "Starting…";
  } else if (u.status === "ready") {
    title = "Update ready";
    sub = `Restart to play ${u.version}.`;
  } else if (u.status === "installing") {
    title = "Installing…";
    sub = "The game will restart in a moment.";
  }

  return (
    <div className="update-card" role="status">
      <div className="update-icon">
        <Icon name={u.status === "ready" ? "sparkle" : "download"} size={22} />
      </div>
      <div className="grow" style={{ minWidth: 0 }}>
        <div className="update-title">{title}</div>
        <div className="update-sub">{sub}</div>
        {u.status === "downloading" && (
          <div className="update-bar">
            <span style={{ width: `${Math.max(4, pct)}%` }} />
          </div>
        )}
        {(u.status === "available" || u.status === "ready") && (
          <div className="row" style={{ gap: 8, marginTop: 10 }}>
            {u.status === "ready" ? (
              <button className="btn primary sm" onClick={installAndRestart}>
                Restart now
              </button>
            ) : (
              <button className="btn primary sm" onClick={download}>
                <Icon name="download" size={16} />
                Download
              </button>
            )}
            <button className="btn sm" onClick={dismissUpdate}>
              Later
            </button>
          </div>
        )}
      </div>
    </div>
  );
}
