import { useEffect, useState, type ReactNode } from "react";
import { AVATAR_COLORS } from "../../shared/types";
import { photoUrl } from "../lib/api";
import { Icon } from "./icons";
import { sfx } from "./sound";

function initials(name: string) {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "?";
  if (parts.length === 1) return parts[0].slice(0, 2);
  return parts[0][0] + parts[1][0];
}

export function avatarColor(index: number) {
  return AVATAR_COLORS[((index % AVATAR_COLORS.length) + AVATAR_COLORS.length) % AVATAR_COLORS.length];
}

/** Player avatar: their photo if they set one, else colour + initials (bots get a little robot). */
export function Avatar({ index, name, size = 40, bot, photo }: { index: number; name: string; size?: number; bot?: boolean; photo?: string | null }) {
  const [broken, setBroken] = useState<string | null>(null);
  const src = bot ? null : photoUrl(photo);
  return (
    <div className="avatar" style={{ ["--size" as string]: `${size}px`, background: avatarColor(index) }}>
      {src && broken !== src ? (
        <img src={src} alt="" draggable={false} loading="lazy" decoding="async" onError={() => setBroken(src)} />
      ) : bot ? (
        <Icon name="bot" />
      ) : (
        initials(name)
      )}
    </div>
  );
}

export function Wordmark({ size = 118, inline }: { size?: number; inline?: boolean }) {
  return (
    <div className={`wordmark display ${inline ? "inline" : ""}`} style={{ fontSize: size }}>
      Read
      <span className="the">the</span>
      {inline ? " " : <br />}
      Room
    </div>
  );
}

export function Modal({
  children,
  onClose,
  title,
  eyebrow,
  wide,
}: {
  children: ReactNode;
  onClose?: () => void;
  title?: ReactNode;
  eyebrow?: string;
  wide?: boolean;
}) {
  useEffect(() => {
    sfx.open();
    return () => sfx.close();
  }, []);
  useEffect(() => {
    if (!onClose) return;
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && onClose();
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);
  return (
    <div className="modal-bg" onMouseDown={(e) => e.target === e.currentTarget && onClose?.()}>
      <div className={`paper modal ${wide ? "wide" : ""}`} role="dialog">
        {(title || onClose) && (
          <div className="modal-head">
            <div className="grow">
              {eyebrow && <div className="eyebrow">{eyebrow}</div>}
              {title && <h2 className="h1">{title}</h2>}
            </div>
            {onClose && (
              <button className="icon-btn" data-sfx="none" onClick={onClose} aria-label="Close">
                <Icon name="close" />
              </button>
            )}
          </div>
        )}
        {children}
      </div>
    </div>
  );
}

export function Switch({ on, onChange, disabled }: { on: boolean; onChange: (v: boolean) => void; disabled?: boolean }) {
  return (
    <button
      role="switch"
      aria-checked={on}
      className={`switch ${on ? "on" : ""}`}
      disabled={disabled}
      style={{ opacity: disabled ? 0.5 : 1 }}
      onClick={() => {
        onChange(!on);
      }}
    />
  );
}

export function Seg<T extends string>({
  value,
  options,
  onChange,
  block,
}: {
  value: T;
  options: { value: T; label: string }[];
  onChange: (v: T) => void;
  block?: boolean;
}) {
  return (
    <div className={`seg ${block ? "block" : ""}`}>
      {options.map((o) => (
        <button
          key={o.value}
          type="button"
          className={value === o.value ? "on" : ""}
          onClick={() => {
            onChange(o.value);
          }}
        >
          {o.label}
        </button>
      ))}
    </div>
  );
}

export function Stepper({
  value,
  onChange,
  min,
  max,
  step = 1,
  format,
  disabled,
}: {
  value: number;
  onChange: (v: number) => void;
  min: number;
  max: number;
  step?: number;
  format?: (v: number) => string;
  disabled?: boolean;
}) {
  const change = (v: number) => {
    onChange(v);
  };
  return (
    <div className="stepper" style={{ opacity: disabled ? 0.6 : 1 }}>
      <button disabled={disabled || value <= min} onClick={() => change(Math.max(min, value - step))} aria-label="Decrease">
        <Icon name="minus" size={16} />
      </button>
      <div className="val">{format ? format(value) : value}</div>
      <button disabled={disabled || value >= max} onClick={() => change(Math.min(max, value + step))} aria-label="Increase">
        <Icon name="plus" size={16} />
      </button>
    </div>
  );
}

export function Check({ on }: { on: boolean }) {
  return <span className={`check ${on ? "on" : ""}`}>{on && <Icon name="check" size={14} strokeWidth={3} />}</span>;
}

export function Spinner() {
  return <div className="spinner" />;
}

export function SettingRow({ label, hint, children }: { label: string; hint?: string; children: ReactNode }) {
  return (
    <div className="row" style={{ padding: "10px 0", gap: 16 }}>
      <div className="grow">
        <div style={{ fontWeight: 800 }}>{label}</div>
        {hint && (
          <div className="muted" style={{ fontSize: 13, fontWeight: 600 }}>
            {hint}
          </div>
        )}
      </div>
      {children}
    </div>
  );
}
