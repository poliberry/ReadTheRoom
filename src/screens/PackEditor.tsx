import { useEffect, useState } from "react";
import { countBlanks } from "../../shared/engine";
import { api } from "../lib/api";
import { parsePackImport } from "../lib/packs";
import { errorMessage, useUI } from "../lib/ui";
import { BackdropSlot } from "../ui/Backdrop";
import { Modal, Seg, Spinner } from "../ui/common";
import { Icon } from "../ui/icons";
import { sfx } from "../ui/sound";
import { nope } from "../ui/Nope";
import { PageHeader } from "./Packs";

interface Draft {
  name: string;
  description: string;
  isPublic: boolean;
  nsfw?: boolean;
  prompts: { text: string; pick: number }[];
  responses: string[];
}

const EMPTY: Draft = { name: "", description: "", isPublic: true, prompts: [], responses: [] };

export function PackEditor() {
  const ui = useUI();
  const id = ui.editingPackId;
  const [draft, setDraft] = useState<Draft | null>(id ? null : EMPTY);
  const [newPrompt, setNewPrompt] = useState("");
  const [newResponse, setNewResponse] = useState("");
  const [importOpen, setImportOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);

  useEffect(() => {
    if (!id) return;
    Promise.all([api.getPack(id), api.listPacks("mine")])
      .then(([p, mine]) => {
        const meta = mine.find((m) => m.id === id);
        setDraft({ name: p.name, description: p.description, isPublic: meta?.isPublic ?? false, nsfw: !!(p.nsfw ?? meta?.nsfw), prompts: p.prompts, responses: p.responses });
      })
      .catch((e) => {
        ui.showToast(errorMessage(e));
        ui.go("packs");
      });
  }, [id]);

  if (!draft)
    return (
      <div className="screen center">
        <Spinner />
      </div>
    );

  const update = (patch: Partial<Draft>) => setDraft({ ...draft, ...patch });
  const addPrompt = () => {
    const text = newPrompt.trim().replace(/_{2,}/g, "_");
    if (!text) return;
    if (nope(text)) return setNewPrompt("");
    sfx.card();
    update({ prompts: [{ text, pick: Math.max(1, Math.min(3, countBlanks(text) || 1)) }, ...draft.prompts] });
    setNewPrompt("");
  };
  const addResponse = () => {
    const text = newResponse.trim();
    if (!text) return;
    if (nope(text)) return setNewResponse("");
    sfx.card();
    update({ responses: [text, ...draft.responses] });
    setNewResponse("");
  };

  const problems: string[] = [];
  if (draft.name.trim().length < 3) problems.push("Add a name");
  if (draft.prompts.length < 1) problems.push("Add a prompt");
  if (draft.responses.length < 2) problems.push("Add at least 2 answers");

  const save = async () => {
    setSaving(true);
    try {
      if (id) await api.updatePack(id, draft);
      else await api.createPack(draft);
      ui.showToast(draft.isPublic ? "Pack published." : "Pack saved.");
      ui.go("packs");
    } catch (e) {
      ui.showToast(errorMessage(e));
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="screen">
      <BackdropSlot />
      <PageHeader eyebrow="Packs" title={id ? "Edit pack" : "New pack"} onBack={() => ui.go("packs")} />
      <div className="page-body col" style={{ gap: 20 }}>
        <div className="paper editor-head" style={{ padding: 22, display: "grid", gridTemplateColumns: "1fr 1.6fr auto", gap: 18, alignItems: "end" }}>
          <label className="field">
            <span>Pack name</span>
            <input value={draft.name} maxLength={60} placeholder="Group Chat Disasters" onChange={(e) => update({ name: e.target.value })} />
          </label>
          <label className="field">
            <span>Description</span>
            <input value={draft.description} maxLength={240} placeholder="What's this pack about?" onChange={(e) => update({ description: e.target.value })} />
          </label>
          <div className="field">
            <span>Visibility</span>
            <Seg
              value={draft.isPublic ? "public" : "private"}
              onChange={(v) => update({ isPublic: v === "public" })}
              options={[
                { value: "private", label: "Private" },
                { value: "public", label: "Public" },
              ]}
            />
          </div>
          <div className="field">
            <span>18+</span>
            <Seg
              value={draft.nsfw ? "yes" : "no"}
              onChange={(v) => update({ nsfw: v === "yes" })}
              options={[
                { value: "no", label: "Everyone" },
                { value: "yes", label: "18+ only" },
              ]}
            />
          </div>
        </div>

        <div className="editor-cols" style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 20, alignItems: "start" }}>
          <Column
            title="Prompts"
            count={draft.prompts.length}
            hint={
              <>
                Use <b>_</b> for a blank. Two blanks means players pick 2 cards.
              </>
            }
            value={newPrompt}
            onChange={setNewPrompt}
            onAdd={addPrompt}
            placeholder="My therapist says _ is a valid coping mechanism."
            maxLength={200}
            accent
          >
            {draft.prompts.map((p, i) => (
              <div key={`${i}-${p.text}`} className="card-row prompt">
                <span className="grow">{p.text.replace(/_+/g, "______")}</span>
                <select value={p.pick} onChange={(e) => update({ prompts: draft.prompts.map((x, j) => (j === i ? { ...x, pick: Number(e.target.value) } : x)) })}>
                  {[1, 2, 3].map((n) => (
                    <option key={n} value={n}>
                      Pick {n}
                    </option>
                  ))}
                </select>
                <button className="x" title="Remove" onClick={() => update({ prompts: draft.prompts.filter((_, j) => j !== i) })}>
                  <Icon name="close" size={16} />
                </button>
              </div>
            ))}
          </Column>
          <Column
            title="Answers"
            count={draft.responses.length}
            hint="Keep them short. You'll want plenty of these."
            value={newResponse}
            onChange={setNewResponse}
            onAdd={addResponse}
            placeholder="A suspiciously moist sandwich."
            maxLength={150}
          >
            {draft.responses.map((r, i) => (
              <div key={`${i}-${r}`} className="card-row response">
                <span className="grow">{r}</span>
                <button className="x" title="Remove" onClick={() => update({ responses: draft.responses.filter((_, j) => j !== i) })}>
                  <Icon name="close" size={16} />
                </button>
              </div>
            ))}
          </Column>
        </div>
      </div>

      {/* save bar */}
      <div className="layer row" style={{ padding: "14px 28px", background: "rgba(10,14,20,0.88)", borderTop: "2px solid rgba(243,237,226,0.1)" }}>
        <button className="btn sm" onClick={() => setImportOpen(true)}>
          <Icon name="upload" size={16} />
          Import
        </button>
        {id && (
          <button className="btn sm" onClick={() => setConfirmDelete(true)}>
            <Icon name="trash" size={16} />
            Delete
          </button>
        )}
        <div className="grow" />
        <span style={{ color: problems.length ? "var(--muted-2)" : "#7fd39a", fontWeight: 700, fontSize: 13 }}>
          {problems.length ? problems.join(" · ") : `${plural(draft.prompts.length, "prompt")} · ${plural(draft.responses.length, "answer")}`}
        </span>
        <button className="btn primary" disabled={saving || problems.length > 0} onClick={save}>
          {saving ? "Saving…" : draft.isPublic ? "Publish pack" : "Save pack"}
        </button>
      </div>

      {importOpen && (
        <ImportModal
          onClose={() => setImportOpen(false)}
          onImport={(r) => {
            update({
              name: draft.name || r.name || "",
              description: draft.description || r.description || "",
              prompts: [...draft.prompts, ...r.prompts],
              responses: [...draft.responses, ...r.responses],
            });
            sfx.deal();
            ui.showToast(`Imported ${r.prompts.length} prompts and ${r.responses.length} answers.`);
            setImportOpen(false);
          }}
        />
      )}
      {confirmDelete && id && (
        <Modal onClose={() => setConfirmDelete(false)} title={`Delete “${draft.name}”?`} eyebrow="This can't be undone">
          <p className="muted" style={{ margin: "0 0 20px", fontWeight: 600 }}>
            This deletes the pack for everyone.
          </p>
          <div className="row" style={{ justifyContent: "flex-end" }}>
            <button className="btn" onClick={() => setConfirmDelete(false)}>
              Keep it
            </button>
            <button
              className="btn primary"
              onClick={async () => {
                try {
                  await api.deletePack(id);
                  ui.go("packs");
                } catch (e) {
                  ui.showToast(errorMessage(e));
                }
              }}
            >
              <Icon name="trash" size={18} />
              Delete pack
            </button>
          </div>
        </Modal>
      )}
    </div>
  );
}

function Column({
  title,
  count,
  hint,
  value,
  onChange,
  onAdd,
  placeholder,
  maxLength,
  accent,
  children,
}: {
  title: string;
  count: number;
  hint: React.ReactNode;
  value: string;
  onChange: (v: string) => void;
  onAdd: () => void;
  placeholder: string;
  maxLength: number;
  accent?: boolean;
  children: React.ReactNode;
}) {
  return (
    <div className="paper col" style={{ padding: 22, gap: 12 }}>
      <div className="row">
        <span style={{ width: 18, height: 24, borderRadius: 4, border: "2px solid var(--ink)", background: accent ? "var(--accent)" : "var(--card)" }} />
        <div className="h2 grow">{title}</div>
        <span className="display num" style={{ fontSize: 30 }}>
          {count}
        </span>
      </div>
      <div className="muted" style={{ fontSize: 13, fontWeight: 600, lineHeight: 1.4 }}>
        {hint}
      </div>
      <form
        className="row"
        onSubmit={(e) => {
          e.preventDefault();
          onAdd();
        }}
      >
        <input className="grow" value={value} maxLength={maxLength} placeholder={placeholder} onChange={(e) => onChange(e.target.value)} />
        <button className="btn dark" disabled={!value.trim()}>
          <Icon name="plus" size={18} />
          Add
        </button>
      </form>
      <div className="col" style={{ gap: 6 }}>
        {count === 0 ? (
          <div style={{ border: "2px dashed rgba(22,19,15,0.2)", borderRadius: 10, padding: "22px 14px", textAlign: "center", fontWeight: 650 }} className="muted">
            No cards yet
          </div>
        ) : (
          children
        )}
      </div>
    </div>
  );
}

function ImportModal({ onClose, onImport }: { onClose: () => void; onImport: (r: ReturnType<typeof parsePackImport>) => void }) {
  const [text, setText] = useState("");
  const [err, setErr] = useState<string | null>(null);
  let preview: ReturnType<typeof parsePackImport> | null = null;
  try {
    preview = text.trim() ? parsePackImport(text) : null;
  } catch {
    preview = null;
  }
  return (
    <Modal onClose={onClose} title="Import cards" eyebrow="JSON or plain text" wide>
      <p className="muted" style={{ margin: "-4px 0 14px", fontSize: 14, fontWeight: 600, lineHeight: 1.5 }}>
        Paste pack JSON (<code>{`{ "black": [...], "white": [...] }`}</code> works) or plain text, one card per line. Lines with <b>_</b> or a <b>?</b> at the end become prompts. Only import cards you're allowed to share.
      </p>
      <textarea rows={9} value={text} onChange={(e) => (setText(e.target.value), setErr(null))} placeholder={"What's that smell?\nI got fired for _.\nA lukewarm pizza pocket."} style={{ fontSize: 14 }} />
      <div className="row" style={{ marginTop: 14 }}>
        <label className="btn sm" style={{ cursor: "pointer" }}>
          <Icon name="upload" size={16} />
          Choose file
          <input
            type="file"
            accept=".json,.txt"
            style={{ display: "none" }}
            onChange={async (e) => {
              const f = e.target.files?.[0];
              if (f) setText(await f.text());
            }}
          />
        </label>
        <span className="muted num" style={{ fontWeight: 700, fontSize: 13 }}>
          {preview ? `Found ${plural(preview.prompts.length, "prompt")} and ${plural(preview.responses.length, "answer")}` : ""}
        </span>
        <div className="grow" />
        {err && <span className="error">{err}</span>}
        <button className="btn" onClick={onClose}>
          Cancel
        </button>
        <button
          className="btn dark"
          disabled={!text.trim()}
          onClick={() => {
            try {
              const r = parsePackImport(text);
              if (!r.prompts.length && !r.responses.length) throw new Error("No cards found.");
              onImport(r);
            } catch (e) {
              setErr(errorMessage(e));
            }
          }}
        >
          Import
        </button>
      </div>
    </Modal>
  );
}

const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? "" : "s"}`;
