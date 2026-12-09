// PickerChip (CRM page system, batch 1; owner 9 Dec 2026: the conversation's Assigned to, Priority and Status "looking
// too plain"): a compact chip that names a field and shows its value (a person with initials, a dot and a word, or a
// status badge), and opens a small menu of the choices. On a phone the menu opens in the admin pop-up's bottom sheet.
// Nothing new is stored: onChange gets the chosen value, and the page writes it as before. Rules in ui/pickerLogic.js.
//
// Keyboard (WAI-ARIA menu button): the chip is a button with aria-haspopup="menu"; ArrowDown, Enter or Space opens the
// menu on the chosen option; arrows, Home and End move; Enter or Space chooses; Escape closes and puts focus back on the
// chip; Tab closes. Each choice is a menuitemradio with aria-checked, and the chosen one carries a check mark.
// readOnly (a role that can't change it): the same look as plain text, no button.
import { useEffect, useId, useRef, useState } from "react";
import { Icon } from "../Icon";
import { Popup } from "./Popup";
import { StatusBadge } from "./StatusBadge";
import { usePhoneLayout } from "../navigation/usePhoneLayout";
import { chipView, pickerKey } from "./pickerLogic.js";
import "./pickerChip.css";

function Value({ kind, view }) {
  if (kind === "person") {
    return (
      <span className={`zpk-person${view.muted ? " is-muted" : ""}`}>
        {view.initials ? <span className="zpk-avatar" aria-hidden="true">{view.initials}</span> : <Icon name={view.icon ?? "person"} size="sm" />}
        {view.label}
      </span>
    );
  }
  if (kind === "badge") return <StatusBadge tone={view.tone === "neutral" ? "" : view.tone}>{view.label}</StatusBadge>;
  return <span className="zpk-dotword"><i className={`zpk-dot t-${view.tone}`} aria-hidden="true" />{view.label}</span>;
}

function Choices({ id, label, kind, options, selected, focus, setFocus, onChoose, onKey, listRef }) {
  return (
    <div ref={listRef} id={id} className="zpk-menu" role="menu" aria-label={label} onKeyDown={onKey}>
      {options.map((o, i) => {
        const view = { label: o.label, tone: o.tone ?? "neutral", muted: o.muted, initials: o.initials, icon: o.icon };
        return (
          <button key={`${o.value}:${o.label}`} type="button" role="menuitemradio" aria-checked={i === selected} tabIndex={i === focus ? 0 : -1}
            className={`zpk-item${i === selected ? " is-on" : ""}`} onMouseEnter={() => setFocus(i)} onClick={() => onChoose(i)}>
            <Value kind={kind} view={view} />
            {i === selected && <Icon name="check" size="sm" className="zpk-check" />}
          </button>
        );
      })}
    </div>
  );
}

export function PickerChip({ label, kind = "dot", options, value, onChange, readOnly = false, disabled = false }) {
  const view = chipView(options, value);
  const phone = usePhoneLayout();
  const id = useId();
  const menuId = `${id}-menu`;
  const [open, setOpen] = useState(false);
  const [focus, setFocus] = useState(0);
  const chip = useRef(null);
  const box = useRef(null);
  const list = useRef(null);

  // focus follows the highlighted choice while the menu is open
  useEffect(() => {
    if (!open) return;
    list.current?.querySelectorAll('[role="menuitemradio"]')[focus]?.focus({ preventScroll: true });
  }, [open, focus]);
  // a click outside closes the desktop menu (the phone sheet has its own scrim)
  useEffect(() => {
    if (!open || phone) return undefined;
    const away = (e) => { if (!box.current?.contains(e.target)) setOpen(false); };
    document.addEventListener("mousedown", away);
    return () => document.removeEventListener("mousedown", away);
  }, [open, phone]);

  const openAt = (i) => { setFocus(Math.max(0, i)); setOpen(true); };
  const close = (refocus) => { setOpen(false); if (refocus) chip.current?.focus(); };
  const choose = (i) => {
    const o = options[i];
    close(true);
    if (o && o.value !== (value ?? "")) onChange(o.value);
  };
  const onKey = (e) => {
    const act = pickerKey(e.key, focus, options.length);
    if (!act) return;
    if (act.close && !act.refocus) { setOpen(false); return; }   // Tab: let focus move on
    e.preventDefault();
    e.stopPropagation();   // Escape closes this menu only, never the pop-up or page around it
    if (act.move !== undefined) setFocus(act.move);
    else if (act.choose !== undefined) choose(act.choose);
    else if (act.close) close(true);
  };

  const field = <span className="zpk-k">{label}</span>;
  if (readOnly) {
    return <span className="zpk is-ro" aria-label={`${label}: ${view.label}`}>{field}<Value kind={kind} view={view} /></span>;
  }
  const choices = (
    <Choices id={menuId} label={label} kind={kind} options={options} selected={view.selected} focus={focus} setFocus={setFocus}
      onChoose={choose} onKey={onKey} listRef={list} />
  );
  return (
    <span className="zpk-wrap" ref={box}>
      <button ref={chip} type="button" className="zpk" disabled={disabled} aria-haspopup="menu" aria-expanded={open} aria-controls={open ? menuId : undefined}
        aria-label={`${label}: ${view.label}`}
        onClick={() => (open ? close(false) : openAt(view.selected))}
        onKeyDown={(e) => { const act = pickerKey(e.key, -1, options.length, { closed: true, selected: view.selected }); if (act && !open) { e.preventDefault(); openAt(act.open); } }}>
        {field}<Value kind={kind} view={view} /><Icon name="expand_more" size="sm" className="zpk-caret" />
      </button>
      {open && !phone && choices}
      {open && phone && (
        <Popup size="dialog" tint="biz" icon="tune" title={label} onClose={() => close(true)} className="zpk-sheet">{choices}</Popup>
      )}
    </span>
  );
}
