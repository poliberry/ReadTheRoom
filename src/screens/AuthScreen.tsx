import { useState } from "react";
import { useAuth } from "../lib/auth";
import { errorMessage } from "../lib/ui";
import { BackdropSlot } from "../ui/Backdrop";
import { Seg, Wordmark } from "../ui/common";

type Mode = "signIn" | "signUp" | "guest";

export function AuthScreen() {
  const [mode, setMode] = useState<Mode>("signIn");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [name, setName] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const auth = useAuth();

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    if (mode === "guest") {
      auth.playAsGuest(name || auth.guest.name);
      return;
    }
    setBusy(true);
    try {
      if (mode === "signIn") await auth.signIn(email, password);
      else await auth.signUp(email, password, name);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="screen">
      <BackdropSlot />
      <div className="menu">
        <div className="col stagger" style={{ gap: 22 }}>
          <Wordmark size={124} />
          <p style={{ fontSize: 19, fontWeight: 650, margin: 0, maxWidth: 380, color: "rgba(243,237,226,0.85)", lineHeight: 1.4 }}>
            A card game for terrible people.
          </p>
        </div>
        <form className="paper col" style={{ width: 420, padding: 30, gap: 16, justifySelf: "start", animation: "deal-in 0.5s var(--spring)" }} onSubmit={submit}>
          <div>
            <div className="eyebrow">{mode === "guest" ? "No account needed" : "Wildmouth Account"}</div>
            <h2 className="h1" style={{ marginTop: 4 }}>
              {mode === "signIn" ? "Sign in" : mode === "signUp" ? "Sign up" : "Play as guest"}
            </h2>
          </div>
          <Seg<Mode>
            block
            value={mode}
            onChange={(m) => (setMode(m), setError(null))}
            options={[
              { value: "signIn", label: "Sign in" },
              { value: "signUp", label: "New account" },
              { value: "guest", label: "Guest" },
            ]}
          />
          {mode !== "guest" && (
            <>
              <label className="field">
                <span>Email</span>
                <input type="email" required autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
              </label>
              <label className="field">
                <span>Password</span>
                <input
                  type="password"
                  required
                  minLength={mode === "signUp" ? 8 : 1}
                  autoComplete={mode === "signUp" ? "new-password" : "current-password"}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                />
              </label>
            </>
          )}
          {mode !== "signIn" && (
            <label className="field">
              <span>Display name</span>
              <input required minLength={2} maxLength={24} value={name} placeholder={mode === "guest" ? auth.guest.name || "Guest" : "Shown to other players"} onChange={(e) => setName(e.target.value)} />
            </label>
          )}
          {mode !== "guest" && (
            <p className="muted" style={{ margin: 0, fontSize: 14, fontWeight: 600, lineHeight: 1.45 }}>
              One account for every Wildmouth game, Read The Room and Sleight of Pen included.
            </p>
          )}
          {mode === "guest" && (
            <p className="muted" style={{ margin: 0, fontSize: 14, fontWeight: 600, lineHeight: 1.45 }}>
              Guests can only play offline against bots. You need an account to play online or make packs.
            </p>
          )}
          {error && <div className="error">{error}</div>}
          <button className="btn primary lg block" disabled={busy} type="submit" style={{ marginTop: 4 }}>
            {busy ? "Loading…" : mode === "signIn" ? "Sign in" : mode === "signUp" ? "Create account" : "Play offline"}
          </button>
        </form>
      </div>
    </div>
  );
}
