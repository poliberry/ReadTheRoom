// Sound packs: browse music and soundboard packs, make your own, upload tracks and clips.
import { useEffect, useRef, useState } from "react";
import { SOUND_LIMITS, type SoundPack, type SoundPackKind, type SoundPackSummary } from "../../shared/types";
import { api } from "../lib/api";
import { useAuth } from "../lib/auth";
import { toMp3 } from "../lib/mp3";
import { uploadSound, type UploadStage } from "../lib/soundUpload";
import { errorMessage, useUI } from "../lib/ui";
import { BackdropSlot } from "../ui/Backdrop";
import { Modal, Seg, SettingRow, Spinner, Switch } from "../ui/common";
import { Icon } from "../ui/icons";
import { ReportModal } from "../ui/TableExtras";
import { usePreview } from "../ui/usePreview";
import { PageHeader } from "./Packs";

const KIND_NAME: Record<SoundPackKind, string> = {
  music: "Music",
  board: "Soundboard",
};

let uploadsOn: Promise<boolean> | null = null;
/** Whether the server can take uploads (asked once). */
export const uploadsEnabled = () =>
  (uploadsOn ??= api.config().then(
    (c) => !!c.uploads,
    () => ((uploadsOn = null), false),
  ));

export function SoundPacks() {
  const ui = useUI();
  const signedIn = useAuth((s) => s.status === "signedIn");
  const [tab, setTab] = useState<"browse" | "mine">("browse");
  const [kind, setKind] = useState<SoundPackKind | "all">("all");
  const [q, setQ] = useState("");
  const [packs, setPacks] = useState<SoundPackSummary[] | null>(null);
  const [open, setOpen] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [reload, setReload] = useState(0);

  useEffect(() => {
    let alive = true;
    setPacks(null);
    const t = window.setTimeout(
      async () => {
        try {
          const list = await api.soundPacks(tab === "mine" ? "mine" : "public", kind === "all" ? undefined : kind, q);
          if (alive) setPacks(list);
        } catch (e) {
          if (!alive) return;
          setPacks([]);
          ui.showToast(errorMessage(e));
        }
      },
      q ? 220 : 0,
    );
    return () => {
      alive = false;
      window.clearTimeout(t);
    };
  }, [tab, kind, q, reload]);

  const newPack = () => (signedIn ? setCreating(true) : ui.showToast("Sign in to make your own sound packs."));

  return (
    <div className="screen">
      <BackdropSlot />
      <PageHeader eyebrow="Packs" title="Sound packs" onBack={() => ui.go("home")}>
        <div className="tabs-dark" style={{ marginLeft: 18 }}>
          <button className={tab === "browse" ? "on" : ""} onClick={() => setTab("browse")}>
            Browse
          </button>
          <button className={tab === "mine" ? "on" : ""} onClick={() => (signedIn ? setTab("mine") : ui.showToast("Sign in to see your sound packs."))}>
            My packs
          </button>
        </div>
      </PageHeader>
      <div className="row layer" style={{ padding: "0 28px 16px", gap: 12, flexWrap: "wrap" }}>
        <label className="search-dark">
          <span>
            <Icon name="search" size={18} />
          </span>
          <input placeholder="Search sound packs" value={q} onChange={(e) => setQ(e.target.value)} />
        </label>
        <div className="tabs-dark">
          {(["all", "music", "board"] as const).map((k) => (
            <button key={k} className={kind === k ? "on" : ""} onClick={() => setKind(k)}>
              {k === "all" ? "All" : KIND_NAME[k]}
            </button>
          ))}
        </div>
        <div className="grow" />
        <button className="btn primary" onClick={newPack}>
          <Icon name="plus" size={18} />
          New sound pack
        </button>
      </div>
      <div className="page-body">
        {!packs ? (
          <div className="empty">
            <Spinner />
          </div>
        ) : packs.length === 0 ? (
          <div className="empty">
            <Icon name="music" size={48} strokeWidth={1.5} />
            <div className="h2">{tab === "mine" ? "No sound packs yet" : "Nothing here yet"}</div>
            <div>
              {tab === "mine"
                ? "Make a music pack for your private rooms, or a soundboard pack of clips."
                : q
                  ? `No results for “${q}”.`
                  : "Be the first to share a pack."}
            </div>
            {tab === "mine" && (
              <button className="btn primary" onClick={newPack}>
                <Icon name="plus" size={18} />
                Create a sound pack
              </button>
            )}
          </div>
        ) : (
          <div
            className="grid stagger"
            style={{
              gridTemplateColumns: "repeat(auto-fill, minmax(min(340px, 100%), 1fr))",
              gap: 18,
            }}
          >
            {packs.map((p) => (
              <SoundPackTile key={p.id} pack={p} onClick={() => setOpen(p.id)} />
            ))}
          </div>
        )}
      </div>
      {open && <SoundPackModal id={open} onClose={() => setOpen(null)} onChanged={() => setReload((n) => n + 1)} />}
      {creating && (
        <NewSoundPack
          onClose={() => setCreating(false)}
          onCreated={(p) => {
            setCreating(false);
            setTab("mine");
            setReload((n) => n + 1);
            setOpen(p.id);
          }}
        />
      )}
    </div>
  );
}

function SoundPackTile({ pack: p, onClick }: { pack: SoundPackSummary; onClick: () => void }) {
  const count = p.youtube
    ? p.youtube.kind === "playlist"
      ? "YouTube playlist"
      : "YouTube video"
    : `${p.fileCount} ${p.kind === "music" ? "track" : "clip"}${p.fileCount === 1 ? "" : "s"}`;
  return (
    <div className="tile click sound-pack" onClick={onClick}>
      <div className={`sp-icon ${p.kind}`}>
        <Icon name={p.kind === "music" ? "music" : "volume"} size={30} />
      </div>
      <div className="col" style={{ gap: 6, minWidth: 0 }}>
        <div className="row" style={{ gap: 6, flexWrap: "wrap" }}>
          <span className="tag outline">{KIND_NAME[p.kind]}</span>
          {p.isOfficial ? (
            <span className="tag accent">Official</span>
          ) : p.isPublic ? (
            <span className="tag">Community</span>
          ) : (
            <span className="tag outline">Private</span>
          )}
        </div>
        <div className="h2" style={{ fontSize: 20 }}>
          {p.name}
        </div>
        <div className="muted sp-desc">{p.description || "No description."}</div>
        <div className="stats">
          <span>{count}</span>
          <span className="grow" />
          <span>{p.isOfficial ? "Read The Room" : (p.ownerName ?? "Anonymous")}</span>
        </div>
      </div>
    </div>
  );
}

function NewSoundPack({ onClose, onCreated }: { onClose: () => void; onCreated: (p: SoundPack) => void }) {
  const [kind, setKind] = useState<SoundPackKind>("music");
  const [name, setName] = useState("");
  const [description, setDescription] = useState("");
  const [isPublic, setIsPublic] = useState(false);
  const [source, setSource] = useState<"files" | "youtube">("files");
  const [youtube, setYoutube] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [canUpload, setCanUpload] = useState<boolean | null>(null);
  useEffect(() => {
    uploadsEnabled().then(setCanUpload);
  }, []);
  const yt = kind === "music" && (source === "youtube" || canUpload === false);
  const create = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setErr(null);
    try {
      onCreated(
        await api.createSoundPack({
          kind,
          name,
          description,
          isPublic,
          youtube: yt ? youtube : undefined,
        }),
      );
    } catch (e) {
      setErr(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };
  return (
    <Modal onClose={onClose} title="New sound pack" eyebrow="Sound packs">
      <form className="col" style={{ gap: 12 }} onSubmit={create}>
        <SettingRow
          label="Kind"
          hint={kind === "music" ? "Plays as the music in private rooms you host" : "Clips anyone at the table can play for Card Points"}
        >
          <Seg<SoundPackKind>
            value={kind}
            onChange={setKind}
            options={[
              { value: "music", label: "Music" },
              { value: "board", label: "Soundboard" },
            ]}
          />
        </SettingRow>
        {kind === "music" && canUpload !== false && (
          <SettingRow label="Tracks from">
            <Seg<"files" | "youtube">
              value={source}
              onChange={setSource}
              options={[
                { value: "files", label: "My files" },
                { value: "youtube", label: "YouTube" },
              ]}
            />
          </SettingRow>
        )}
        {kind === "board" && canUpload === false && (
          <div className="sb-note muted">Uploads aren't set up on this server yet, so soundboard packs can't take clips.</div>
        )}
        <label className="field">
          <span>Name</span>
          <input
            value={name}
            maxLength={60}
            placeholder={kind === "music" ? "Road trip bangers" : "Office classics"}
            onChange={(e) => setName(e.target.value)}
            autoFocus
          />
        </label>
        <label className="field">
          <span>Description</span>
          <input value={description} maxLength={240} placeholder="What's in it?" onChange={(e) => setDescription(e.target.value)} />
        </label>
        {yt && (
          <label className="field">
            <span>YouTube playlist or video link</span>
            <input value={youtube} maxLength={300} placeholder="youtube.com/playlist?list=…" onChange={(e) => setYoutube(e.target.value)} />
          </label>
        )}
        <SettingRow label="Public" hint="Anyone can find and use it. Only share sounds you have the right to share">
          <Switch on={isPublic} onChange={setIsPublic} />
        </SettingRow>
        {err && (
          <div className="sb-note" role="alert">
            {err}
          </div>
        )}
        <div className="row" style={{ justifyContent: "flex-end", gap: 10 }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button className="btn primary" disabled={busy || !name.trim() || (yt && !youtube.trim())}>
            {busy ? "Creating…" : yt ? "Create" : "Create and add sounds"}
          </button>
        </div>
      </form>
    </Modal>
  );
}

interface Uploading {
  key: string;
  name: string;
  progress: number;
  stage?: UploadStage;
  error?: string;
}

/** Files from before uploads were all converted to MP3 (some players can't play them). */
const notMp3 = (url: string) => !/\.mp3$/i.test(new URL(url).pathname);

/** One pack: listen to its sounds; its maker also edits it and uploads files here. */
export function SoundPackModal({ id, onClose, onChanged }: { id: string; onClose: () => void; onChanged?: () => void }) {
  const ui = useUI();
  const me = useAuth((a) => a.me?.id);
  const signedIn = useAuth((a) => a.status === "signedIn");
  const [pack, setPack] = useState<SoundPack | null>(null);
  const [uploads, setUploads] = useState<Uploading[]>([]);
  const [reporting, setReporting] = useState(false);
  const [canUpload, setCanUpload] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const fileInput = useRef<HTMLInputElement>(null);
  const preview = usePreview(pack?.kind === "music" ? "music" : "sfx");
  useEffect(() => {
    api.soundPack(id).then(setPack, (e) => (ui.showToast(errorMessage(e)), onClose()));
    uploadsEnabled().then(setCanUpload);
    return () => preview.stop();
  }, [id]);
  if (!pack)
    return (
      <Modal onClose={onClose} title="Sound pack" eyebrow="Sound packs">
        <div className="center" style={{ padding: 40 }}>
          <Spinner />
        </div>
      </Modal>
    );
  const mine = !!me && pack.ownerId === me;
  const limits = SOUND_LIMITS[pack.kind];
  const save = async (patch: Parameters<typeof api.updateSoundPack>[1]) => {
    try {
      setPack(await api.updateSoundPack(pack.id, patch));
      onChanged?.();
    } catch (e) {
      ui.showToast(errorMessage(e));
    }
  };
  const progressOf = (key: string) => (p: number, stage: UploadStage) => setUploads((u) => u.map((x) => (x.key === key ? { ...x, progress: p, stage } : x)));
  const failed = (key: string, e: unknown) => setUploads((u) => u.map((x) => (x.key === key ? { ...x, error: errorMessage(e) } : x)));
  const addFiles = async (files: FileList | null) => {
    if (!files?.length) return;
    const list = [...files].slice(0, limits.files - pack.files.length);
    const rows = list.map((f, i) => ({
      key: `${Date.now()}-${i}`,
      name: f.name,
      progress: 0,
    }));
    setUploads((u) => [...u, ...rows]);
    // one at a time, so a slow connection isn't split many ways
    for (const [i, f] of list.entries()) {
      const key = rows[i].key;
      try {
        const next = await uploadSound(pack.id, pack.kind, f, progressOf(key));
        setPack(next);
        setUploads((u) => u.filter((x) => x.key !== key));
        onChanged?.();
      } catch (e) {
        failed(key, e);
      }
    }
  };
  /** Swap files uploaded in other formats for MP3s, one by one (the original stays until its MP3 is in). */
  const convertOld = async () => {
    const old = pack.files.filter((f) => notMp3(f.url));
    const rows = old.map((f) => ({ key: `cv-${f.id}`, name: f.name, progress: 0, stage: "converting" as const }));
    setUploads((u) => [...u, ...rows]);
    let current = pack;
    for (const [i, f] of old.entries()) {
      const key = rows[i].key;
      try {
        const res = await fetch(f.url);
        if (!res.ok) throw new Error(`${f.name}: couldn't download it (${res.status}).`);
        const ext = new URL(f.url).pathname.split(".").pop() ?? "";
        const blob = await res.blob();
        const { file } = await toMp3(new File([blob], `${f.name}.${ext}`, { type: blob.type }), { onProgress: (p) => progressOf(key)(p, "converting") });
        // a full pack needs the old file out first
        if (current.files.length >= limits.files) current = await api.deleteSoundFile(pack.id, f.id);
        current = await uploadSound(pack.id, pack.kind, new File([file], `${f.name}.mp3`, { type: "audio/mpeg" }), progressOf(key));
        if (current.files.some((x) => x.id === f.id)) current = await api.deleteSoundFile(pack.id, f.id);
        setPack(current);
        setUploads((u) => u.filter((x) => x.key !== key));
        onChanged?.();
      } catch (e) {
        failed(key, e);
      }
    }
  };
  const removeFile = async (fileId: number) => {
    try {
      setPack(await api.deleteSoundFile(pack.id, fileId));
      onChanged?.();
    } catch (e) {
      ui.showToast(errorMessage(e));
    }
  };
  const deletePack = async () => {
    try {
      await api.deleteSoundPack(pack.id);
      onChanged?.();
      onClose();
      ui.showToast("Sound pack deleted.");
    } catch (e) {
      ui.showToast(errorMessage(e));
    }
  };
  const ytUrl = pack.youtube
    ? pack.youtube.kind === "playlist"
      ? `https://www.youtube.com/playlist?list=${pack.youtube.id}`
      : `https://www.youtube.com/watch?v=${pack.youtube.id}`
    : null;

  return (
    <Modal
      onClose={onClose}
      title={pack.name}
      eyebrow={`${KIND_NAME[pack.kind]} pack · ${pack.isOfficial ? "Official" : `by ${pack.ownerName ?? "Anonymous"}`}`}
      wide
    >
      {mine ? (
        <div className="col" style={{ gap: 10, marginBottom: 14 }}>
          <div className="row" style={{ gap: 10, flexWrap: "wrap" }}>
            <label className="field grow">
              <span>Name</span>
              <input
                defaultValue={pack.name}
                maxLength={60}
                onBlur={(e) => e.target.value.trim() && e.target.value.trim() !== pack.name && save({ name: e.target.value })}
              />
            </label>
            <label className="field" style={{ flex: "2 1 260px" }}>
              <span>Description</span>
              <input
                defaultValue={pack.description}
                maxLength={240}
                onBlur={(e) => e.target.value !== pack.description && save({ description: e.target.value })}
              />
            </label>
          </div>
          <SettingRow label="Public" hint="Anyone can find and use it. Only share sounds you have the right to share">
            <Switch on={pack.isPublic} onChange={(v) => save({ isPublic: v })} />
          </SettingRow>
        </div>
      ) : (
        pack.description && (
          <p className="muted" style={{ margin: "-6px 0 14px", fontWeight: 600, lineHeight: 1.45 }}>
            {pack.description}
          </p>
        )
      )}

      {ytUrl ? (
        <div
          className="tile flat"
          style={{
            padding: 14,
            display: "flex",
            gap: 12,
            alignItems: "center",
          }}
        >
          <Icon name="music" size={22} />
          <div className="grow" style={{ fontWeight: 700, minWidth: 0 }}>
            Plays a YouTube {pack.youtube!.kind}.{" "}
            <span className="muted" style={{ fontWeight: 600 }}>
              Hosts pick it under Room music in a private room's lobby.
            </span>
          </div>
          <a className="btn sm" href={ytUrl} target="_blank" rel="noreferrer">
            Open on YouTube
          </a>
        </div>
      ) : (
        <>
          <div className="row" style={{ marginBottom: 8 }}>
            <div className="eyebrow grow">
              {pack.files.length} {pack.kind === "music" ? "track" : "clip"}
              {pack.files.length === 1 ? "" : "s"}
            </div>
            {mine && canUpload && pack.files.length < limits.files && (
              <>
                <input ref={fileInput} type="file" accept="audio/*" multiple hidden onChange={(e) => (addFiles(e.target.files), (e.target.value = ""))} />
                <button className="btn sm dark" onClick={() => fileInput.current?.click()}>
                  <Icon name="upload" size={15} /> Add {pack.kind === "music" ? "tracks" : "clips"}
                </button>
              </>
            )}
          </div>
          {mine && !canUpload && <div className="sb-note muted">Uploads aren't set up on this server yet.</div>}
          {mine && canUpload && (
            <div className="muted" style={{ fontSize: 12, fontWeight: 650, marginBottom: 8 }}>
              {pack.kind === "music"
                ? `Any audio file: it's turned into an MP3 so everyone can play it. Up to ${limits.fileBytes / 1024 / 1024} MB each as an MP3, ${limits.files} tracks per pack.`
                : `Any audio file: it's turned into an MP3 so everyone can play it. Up to ${SOUND_LIMITS.board.seconds} seconds and 1 MB each, ${limits.files} clips per pack.`}
            </div>
          )}
          {mine && canUpload && pack.files.some((f) => notMp3(f.url)) && !uploads.some((u) => u.key.startsWith("cv-") && !u.error) && (
            <div className="row tile flat" style={{ padding: "8px 8px 8px 12px", gap: 10, marginBottom: 8, fontSize: 12.5, fontWeight: 700 }}>
              <span className="grow">
                {pack.files.filter((f) => notMp3(f.url)).length} file
                {pack.files.filter((f) => notMp3(f.url)).length === 1 ? " isn't an MP3, so it" : "s aren't MP3s, so they"} might not play for everyone. MP3
                plays everywhere.
              </span>
              <button className="btn sm dark" onClick={convertOld}>
                Convert to MP3
              </button>
            </div>
          )}
          <div className="sp-files">
            {pack.files.map((f) => (
              <div key={f.id} className="sb-row">
                <button
                  className="icon-btn sm"
                  data-sfx="none"
                  aria-label={preview.playing === f.id ? `Stop ${f.name}` : `Listen to ${f.name}`}
                  onClick={() => preview.toggle(f.id, f.url, pack.kind === "board" ? SOUND_LIMITS.board.seconds : undefined)}
                >
                  <Icon name={preview.playing === f.id ? "pause" : "play"} size={13} />
                </button>
                <div className="grow sb-text">
                  <div className="sb-name" title={f.name}>
                    {f.name}
                  </div>
                  <div className="sb-meta">
                    {formatTime(f.duration)} · {formatSize(f.bytes)}
                  </div>
                </div>
                {mine && (
                  <button className="icon-btn sm" title="Remove" aria-label={`Remove ${f.name}`} onClick={() => removeFile(f.id)}>
                    <Icon name="trash" size={13} />
                  </button>
                )}
              </div>
            ))}
            {uploads.map((u) => (
              <div key={u.key} className="sb-row">
                <Icon name="upload" size={15} />
                <div className="grow sb-text">
                  <div className="sb-name">{u.name}</div>
                  {u.error ? (
                    <div className="sb-meta" style={{ color: "var(--accent-2)" }}>
                      {u.error}
                    </div>
                  ) : (
                    <>
                      <div className="sb-meta">{u.stage === "converting" ? "Converting to MP3…" : u.stage === "uploading" ? "Uploading…" : "Waiting…"}</div>
                      <div className="sp-progress">
                        <i style={{ width: `${Math.round(u.progress * 100)}%` }} />
                      </div>
                    </>
                  )}
                </div>
                {u.error && (
                  <button className="icon-btn sm" aria-label="Dismiss" onClick={() => setUploads((x) => x.filter((y) => y.key !== u.key))}>
                    <Icon name="close" size={13} />
                  </button>
                )}
              </div>
            ))}
            {!pack.files.length && !uploads.length && (
              <div className="muted" style={{ padding: "18px 4px", fontWeight: 650 }}>
                {mine ? "Nothing in here yet. Add some sounds." : "Nothing in here yet."}
              </div>
            )}
          </div>
        </>
      )}

      <div className="row" style={{ marginTop: 18, gap: 10 }}>
        {!mine && !pack.isOfficial && signedIn && (
          <button className="btn sm" onClick={() => setReporting(true)} title="Report this pack">
            <Icon name="flag" size={15} /> Report
          </button>
        )}
        {mine &&
          (confirmDelete ? (
            <>
              <span style={{ fontWeight: 700 }}>Delete this pack and its sounds?</span>
              <button className="btn sm danger" onClick={deletePack}>
                Delete
              </button>
              <button className="btn sm" onClick={() => setConfirmDelete(false)}>
                Keep
              </button>
            </>
          ) : (
            <button className="btn sm" onClick={() => setConfirmDelete(true)}>
              <Icon name="trash" size={15} /> Delete pack
            </button>
          ))}
        <div className="grow" />
        <button className="btn dark" onClick={onClose}>
          Close
        </button>
      </div>
      {reporting && (
        <ReportModal what={pack.name} onClose={() => setReporting(false)} onReport={(reason) => api.reportSoundPack(pack.id, reason).then(() => {})} />
      )}
    </Modal>
  );
}

export const formatTime = (s: number) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

const formatSize = (b: number) => (b < 1024 * 1024 ? `${Math.max(1, Math.round(b / 1024))} KB` : `${(b / 1024 / 1024).toFixed(1)} MB`);
