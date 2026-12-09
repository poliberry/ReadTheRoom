import { create } from "zustand";
import { api, ApiError, clearCache, setTokenProvider, type Me } from "./api";
import { ACHIEVEMENTS, unlocked } from "../../shared/achievements";
import { useUI } from "./ui";

const SESSION_KEY = "rtr.session";
const GUEST_KEY = "rtr.guest";

export interface GuestProfile {
  name: string;
  avatar: number;
  photo?: string | null; // data: URL, kept on this device only
  cardPoints?: number;
}

interface AuthState {
  status: "loading" | "signedOut" | "signedIn" | "guest";
  me: Me | null;
  guest: GuestProfile;
  signIn(email: string, password: string): Promise<void>;
  signUp(email: string, password: string, name: string): Promise<void>;
  signOut(): Promise<void>;
  playAsGuest(name: string): void;
  refreshMe(): Promise<void>;
  updateProfile(patch: { name?: string; avatar?: number }): Promise<void>;
  /** Set (data: URL) or clear (null) the profile picture. */
  setPhoto(data: string | null): Promise<void>;
}

let session: string | null = localStorage.getItem(SESSION_KEY);
let jwt: { token: string; exp: number } | null = null;
let inflight: Promise<string | null> | null = null;

function decodeExp(token: string): number {
  try {
    const payload = JSON.parse(atob(token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));
    return (payload.exp ?? 0) * 1000;
  } catch {
    return Date.now() + 5 * 60_000;
  }
}

async function getToken(): Promise<string | null> {
  if (!session) return null;
  if (jwt && jwt.exp - Date.now() > 60_000) return jwt.token;
  inflight ??= api
    .refresh(session)
    .then((r) => {
      jwt = { token: r.jwt, exp: decodeExp(r.jwt) };
      return r.jwt;
    })
    .catch((e) => {
      if (e instanceof ApiError && e.status === 401) {
        session = null;
        localStorage.removeItem(SESSION_KEY);
        useAuth.setState({ status: "signedOut", me: null });
      }
      return null;
    })
    .finally(() => (inflight = null));
  return inflight;
}
setTokenProvider(getToken);

function loadGuest(): GuestProfile {
  try {
    const g = JSON.parse(localStorage.getItem(GUEST_KEY) ?? "");
    if (g?.name) return g;
  } catch {
    /* ignore */
  }
  return { name: "", avatar: Math.floor(Math.random() * 12) };
}

export const useAuth = create<AuthState>((set, get) => ({
  status: "loading",
  me: null,
  guest: loadGuest(),

  async signIn(email, password) {
    const r = await api.signIn(email.trim(), password);
    session = r.session ?? null;
    jwt = { token: r.jwt, exp: decodeExp(r.jwt) };
    if (session) localStorage.setItem(SESSION_KEY, session);
    await get().refreshMe();
  },

  async signUp(email, password, name) {
    const r = await api.signUp(email.trim(), password, name.trim());
    session = r.session ?? null;
    jwt = { token: r.jwt, exp: decodeExp(r.jwt) };
    if (session) localStorage.setItem(SESSION_KEY, session);
    await get().refreshMe();
  },

  async signOut() {
    const s = session;
    session = null;
    jwt = null;
    localStorage.removeItem(SESSION_KEY);
    clearCache();
    set({ status: "signedOut", me: null });
    if (s) await api.signOut(s).catch(() => {});
  },

  playAsGuest(name) {
    const guest = { ...get().guest, name: name.trim() || "Guest" };
    localStorage.setItem(GUEST_KEY, JSON.stringify(guest));
    set({ guest, status: "guest" });
  },

  async refreshMe() {
    const me = await api.me();
    set({ me, status: "signedIn" });
    announceAchievements(me);
  },

  async updateProfile(patch) {
    if (get().status === "signedIn") {
      await api.updateMe(patch);
      await get().refreshMe();
    } else {
      const guest = { ...get().guest, ...patch } as GuestProfile;
      localStorage.setItem(GUEST_KEY, JSON.stringify(guest));
      set({ guest });
    }
  },

  async setPhoto(data) {
    if (get().status === "signedIn") {
      if (data) await api.setPhoto(data);
      else await api.removePhoto();
      await get().refreshMe();
    } else {
      const guest = { ...get().guest, photo: data };
      localStorage.setItem(GUEST_KEY, JSON.stringify(guest));
      set({ guest });
    }
  },
}));

/** Restore a saved session on startup. */
export async function bootstrapAuth() {
  if (!session) {
    useAuth.setState({ status: "signedOut" });
    return;
  }
  try {
    await useAuth.getState().refreshMe();
  } catch {
    // offline or expired: fall back to sign-in screen (session kept if it was just a network error)
    useAuth.setState({ status: session ? "signedOut" : "signedOut" });
  }
}

export function displayName() {
  const s = useAuth.getState();
  return s.me?.name ?? s.guest.name ?? "You";
}

export function displayPhoto(): string | null {
  const s = useAuth.getState();
  return s.status === "signedIn" ? (s.me?.photo ?? null) : (s.guest.photo ?? null);
}

export function displayCardPoints(): number {
  const s = useAuth.getState();
  return s.status === "signedIn" ? (s.me?.cardPoints ?? 0) : (s.guest.cardPoints ?? 0);
}

/** Apply Card Points won or spent in an offline game to this account (or this device for guests). */
export async function adjustCardPoints(delta: number) {
  if (!delta) return;
  const s = useAuth.getState();
  if (s.status === "signedIn" && s.me) {
    const me = s.me;
    useAuth.setState({ me: { ...me, cardPoints: Math.max(0, me.cardPoints + delta) } });
    const r = await api.addCardPoints(delta).catch(() => null);
    if (r) useAuth.setState({ me: { ...useAuth.getState().me!, cardPoints: r.cardPoints } });
  } else {
    const guest = { ...s.guest, cardPoints: Math.max(0, (s.guest.cardPoints ?? 0) + delta) };
    localStorage.setItem(GUEST_KEY, JSON.stringify(guest));
    useAuth.setState({ guest });
  }
}

export function displayAvatar() {
  const s = useAuth.getState();
  return s.me?.avatar ?? s.guest.avatar ?? 0;
}

/** Toast achievements unlocked since this device last saw the profile (silent the first time). */
function announceAchievements(me: Me) {
  if (!me.stats) return;
  const key = `rtr.achievements.${me.id}`;
  const have = unlocked(me.stats).map((a) => a.id);
  const seen = localStorage.getItem(key);
  localStorage.setItem(key, JSON.stringify(have));
  if (seen === null) return;
  let before: string[] = [];
  try {
    before = JSON.parse(seen);
  } catch {
    /* start over */
  }
  const fresh = ACHIEVEMENTS.filter((a) => have.includes(a.id) && !before.includes(a.id));
  if (fresh.length)
    setTimeout(() => useUI.getState().showToast(`${fresh[0].icon} Achievement unlocked: ${fresh.map((a) => a.name).join(", ")}`), 1200);
}
