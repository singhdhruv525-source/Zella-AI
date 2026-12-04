// The visual parts every Popup body is built from (the approved mock-up's design spec): chips with a word, icon rows,
// mini cards, a fill bar, the timeline, approval slots, before and after, the what happens list, the typed confirm,
// fields, alerts, check rows, the receipt and the slot bar, and the sent state. Tokens only (UX-13); a color always
// sits next to a word (UX-14).
import { useId } from "react";
import { Icon } from "../BusinessUI";
import { initialsOf, keepBrand, typedState, wordTiles } from "./popupLogic.js";

// A chip with a word. tone: "" quiet, "w" waiting, "d" danger, "c" coral (now, after), "ok" done, "on" live, "plain".
export function Tag({ tone = "", children }) {
  return <span className={tone ? `zp-tag ${tone}` : "zp-tag"}>{children}</span>;
}

export function IconRows({ children }) {
  return <div className="zp-irows">{children}</div>;
}
export function IconRow({ icon, label, value, right = null }) {
  return (
    <div className="zp-irow">
      <span className="zp-ii" aria-hidden="true"><Icon name={icon} /></span>
      <small>{label}</small>
      <b>{keepBrand(value)}</b>
      {right && <span className="zp-iright">{right}</span>}
    </div>
  );
}

export function Minis({ children }) {
  return <div className="zp-minis">{children}</div>;
}
export function Mini({ tint = "", label, value, note = null }) {
  return (
    <div className={tint ? `zp-mini ${tint}` : "zp-mini"}>
      <span>{label}</span>
      <b>{value}</b>
      {note && <small>{note}</small>}
    </div>
  );
}

export function Fill({ label, value, part = 0 }) {
  const pct = Math.max(0, Math.min(100, Math.round(part * 100)));
  return (
    <div className="zp-fill">
      <div className="zp-lbl"><span>{label}</span><span>{value}</span></div>
      <div className="zp-bar" aria-hidden="true"><i style={{ width: `${pct}%` }} /></div>
    </div>
  );
}

// A box with a small heading, for a group of parts.
export function Box({ title = null, ask = false, children }) {
  return <div className={ask ? "zp-box ask" : "zp-box"}>{title && <p className="zp-h3">{title}</p>}{children}</div>;
}

// The timeline: done is midnight with a check, now is coral, to do is quiet. Each event may carry a chip.
export function Timeline({ children, label }) {
  return <ol className="zp-tl" aria-label={label}>{children}</ol>;
}
export function TimelineItem({ state = "", icon = "radio_button_unchecked", title, note = null, tag = null }) {
  return (
    <li className={state}>
      <span className="zp-dot" aria-hidden="true"><Icon name={state === "done" ? "check" : icon} /></span>
      <b>{title}</b>
      {tag}
      {note && <span>{note}</span>}
    </li>
  );
}

// Initials in a nova or core tint.
export function Avatar({ name, alt = false }) {
  return <span className={alt ? "zp-av b" : "zp-av"} aria-hidden="true">{initialsOf(name)}</span>;
}

// Approval slots: solid with Approved when done, dashed while waiting, and Your turn on the slot that waits for the viewer.
export function Approvals({ children }) {
  return <div className="zp-apprs">{children}</div>;
}
export function ApprovalSlot({ name, note, state = "waiting", alt = false }) {
  const tag = state === "done" ? <Tag tone="ok">Approved</Tag> : state === "yours" ? <Tag tone="c">Your turn</Tag> : state === "no" ? <Tag tone="d">Declined</Tag> : <Tag tone="w">Waiting</Tag>;
  return (
    <div className={state === "done" ? "zp-appr yes" : "zp-appr empty"}>
      <Avatar name={name} alt={alt} />
      <b>{name}</b>
      <small>{note}</small>
      {tag}
    </div>
  );
}

// Before and after: the Now card, an arrow and the After card (or Same when nothing changes).
export function BeforeAfter({ label, now, after, nowNote = null, afterNote = null, same = false, danger = false }) {
  return (
    <div className="zp-ba">
      <div className="zp-now"><Tag tone="plain">Now</Tag><span>{label}</span><b>{now}</b>{nowNote && <small>{nowNote}</small>}</div>
      <div className="zp-arr" aria-hidden="true"><Icon name="arrow_forward" /></div>
      {same
        ? <div className="zp-now"><Tag tone="plain">Same</Tag><span>{label}</span><b>{after}</b>{afterNote && <small>{afterNote}</small>}</div>
        : <div className={danger ? "zp-aft d" : "zp-aft"}><Tag tone={danger ? "d" : "c"}>After</Tag><span>{label}</span><b>{after}</b>{afterNote && <small>{afterNote}</small>}</div>}
    </div>
  );
}

// What happens: icon rows on a quiet fill; in a danger dialog the icons are red.
export function What({ items, danger = false, label = "What happens" }) {
  return (
    <ul className={danger ? "zp-what d" : "zp-what"} aria-label={label}>
      {items.filter(Boolean).map(([icon, text], i) => <li key={i}><span className="zp-ii" aria-hidden="true"><Icon name={icon} /></span><span>{keepBrand(text)}</span></li>)}
    </ul>
  );
}

// A field: its label, an input box with an optional icon, a helper line and an error that is read out.
export function Field({ label, icon = null, hint = null, error = null, className = "", children }) {
  const id = useId();
  return (
    <label className={["zp-field", error ? "bad" : "", className].filter(Boolean).join(" ")}>
      <span>{label}</span>
      <div className="zp-inp">{icon && <Icon name={icon} />}{children}</div>
      {error && <span className="zp-err" role="alert" id={id}><Icon name="warning" />{error}</span>}
      {hint && <small>{hint}</small>}
    </label>
  );
}

// The typed confirm: the word as letter tiles; the box turns midnight and says Matches once it matches, and says
// plainly when it doesn't match yet.
export function TypedConfirm({ word, value, onChange, verb = "confirm", caseless = false, disabled = false }) {
  const st = typedState(value, word, { caseless });
  const errId = useId();
  return (
    <label className={["zp-field", "zp-typed", st === "match" ? "ok" : "", st === "wrong" ? "bad" : ""].filter(Boolean).join(" ")}>
      <span>Type <span className="zp-word" aria-hidden="true">{wordTiles(word).map((ch, i) => <i key={i} className={ch === " " ? "gap" : undefined}>{ch}</i>)}</span> to {verb}</span>
      <div className="zp-inp">
        <input value={value} onChange={(e) => onChange(e.target.value)} autoComplete="off" spellCheck={false} disabled={disabled}
          aria-label={`Type ${word} to ${verb}`} aria-invalid={st === "wrong" || undefined} aria-describedby={st === "wrong" ? errId : undefined} />
      </div>
      {st === "match" && <span className="zp-match"><Icon name="check" />Matches</span>}
      {st === "wrong" && <span className="zp-err" id={errId}><Icon name="warning" />That doesn&apos;t match {word} yet.</span>}
    </label>
  );
}

// An alert: d for an error or a refusal (what happened, whether anything changed, what to do), n for a quiet note.
export function Alert({ tone = "n", icon, title, children, role }) {
  return (
    <div className={`zp-alert ${tone}`} role={role ?? (tone === "d" ? "alert" : undefined)}>
      <Icon name={icon ?? (tone === "d" ? "warning" : "info")} />
      {title && <b>{title}</b>}
      {children && <span>{keepBrand(children)}</span>}
    </div>
  );
}

// A check row: a big tick box with its words and a Done or To do chip.
export function CheckRow({ checked, onChange, disabled = false, children }) {
  return (
    <label className="zp-ck">
      <input type="checkbox" checked={checked} disabled={disabled} onChange={(e) => onChange(e.target.checked)} />
      <span className="zp-bx" aria-hidden="true"><Icon name="check" /></span>
      <span>{children}</span>
      {checked ? <Tag tone="ok">Done</Tag> : <Tag>To do</Tag>}
    </label>
  );
}

// The receipt: an apex band with the big amount, icon lines, a total line and a stamp for what isn't charged.
export function Receipt({ head, big, unit = null, chip = null, lines, stamp = null, label = "Summary" }) {
  return (
    <div className="zp-rcpt" role="group" aria-label={label}>
      <div className="zp-rh"><div><div className="zp-rk">{head}</div><div className="zp-big">{big}{unit && <small> {unit}</small>}</div></div>{chip}</div>
      <div className="zp-rl">
        {lines.filter(Boolean).map(({ icon, label: l, value, note, total }, i) => (
          <div key={i} className={total ? "zp-rline tot" : "zp-rline"}>
            <span className="zp-ii" aria-hidden="true"><Icon name={icon} /></span><span>{l}</span><b>{value}</b>{note && <small>{note}</small>}
          </div>
        ))}
      </div>
      {stamp && <div className="zp-stamp" role="note"><Icon name="lock" />{stamp}</div>}
    </div>
  );
}

// The slot bar: included slots in apex, the new paid one in coral with a dashed edge.
export function Slots({ items, label }) {
  return (
    <div className="zp-slots" role="img" aria-label={label}>
      {items.map((s, i) => <div key={i} className={s.paid ? "zp-slot new" : "zp-slot"}><Icon name={s.icon ?? "store"} /><b>{s.name}</b><small>{s.note}</small></div>)}
    </div>
  );
}

// A document sheet with its file chip, for the Verification desk.
export function DocSheet({ name, size, children }) {
  return (
    <div className="zp-doc">
      <div className="zp-sheet" aria-hidden="true"><i className="h" /><i /><i /><i style={{ width: "80%" }} /><i /><i style={{ width: "60%" }} /></div>
      <Tag tone="plain">{name}{size ? `, ${size}` : ""}</Tag>
      {children}
    </div>
  );
}

// The sent or done state: a soft check that draws once, a big line and what comes next.
export function Done({ title, children }) {
  return (
    <div className="zp-sent" role="status">
      <div className="zp-tick" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg></div>
      <div className="zp-bigline">{title}</div>
      {children}
    </div>
  );
}

// The section title in a wide panel: an icon tile, the step's name and one line under it.
export function StepTitle({ icon, title, sub }) {
  return <div className="zp-stitle"><span className="zp-si" aria-hidden="true"><Icon name={icon} /></span><h3>{title}</h3>{sub && <span>{sub}</span>}</div>;
}
