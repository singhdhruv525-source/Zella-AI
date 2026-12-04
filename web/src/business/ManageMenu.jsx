// The Manage menu in a business's page header: the lifecycle actions (suspend or reactivate, cancel at the end of the
// month or undo it), which used to sit in a card at the bottom of the Overview tab. Each choice opens the page's
// existing confirm dialog with a reason; the server checks businesses.lifecycle again.
// Keyboard (WAI-ARIA menu button): Enter, Space or Arrow Down opens it on the first item; Arrow keys, Home and End move;
// Escape closes it and puts focus back on the button; moving focus out, a click outside or a choice closes it.
import { useEffect, useRef, useState } from "react";
import { Icon } from "../BusinessUI";
import { tabKeyTarget } from "./tabs";

const MOVE = { ArrowDown: "ArrowRight", ArrowUp: "ArrowLeft", Home: "Home", End: "End" };

// items: [{ key, label, detail, danger, run }]; id and label name the menu when a page has more than one
export default function ManageMenu({ items, disabled, id = "bd-manage-list", label = "Manage this business" }) {
  const [open, setOpen] = useState(false);
  const box = useRef(null);
  const button = useRef(null);
  const pressing = useRef(false);   // a pointer is pressing Manage: its own click will close the menu
  const entries = () => [...(box.current?.querySelectorAll("[role=menuitem]") ?? [])];
  useEffect(() => {
    if (!open) return undefined;
    const away = (e) => { if (!box.current?.contains(e.target)) setOpen(false); };
    const key = (e) => { if (e.key === "Escape") { setOpen(false); button.current?.focus(); } };
    document.addEventListener("mousedown", away);
    document.addEventListener("keydown", key);
    entries()[0]?.focus();
    return () => { document.removeEventListener("mousedown", away); document.removeEventListener("keydown", key); };
  }, [open]);
  const onListKey = (e) => {
    const list = entries();
    const at = list.indexOf(document.activeElement);
    const next = MOVE[e.key] ? tabKeyTarget(MOVE[e.key], Math.max(at, 0), list.length) : null;
    if (next === null) return;
    e.preventDefault();
    list[next]?.focus();
  };
  if (!items.length) return null;
  return (
    <div className="bd-manage-menu" ref={box}>
      <button ref={button} type="button" className="owner-secondary-button" aria-haspopup="menu" aria-expanded={open} aria-controls={id}
        disabled={disabled}
        onPointerDown={() => {
          pressing.current = true;
          // a press that ends off the button never clicks it: forget the press and close the menu it left open
          const end = (e) => {
            document.removeEventListener("pointerup", end);
            document.removeEventListener("pointercancel", end);
            pressing.current = false;
            if (e.type === "pointercancel" || !button.current?.contains(e.target)) setOpen(false);
          };
          document.addEventListener("pointerup", end);
          document.addEventListener("pointercancel", end);
        }}
        onClick={() => { pressing.current = false; setOpen((o) => !o); }}
        onKeyDown={(e) => { if (e.key === "ArrowDown" && !open) { e.preventDefault(); setOpen(true); } }}>
        Manage <Icon name="expand_more" size="sm" />
      </button>
      {open && (
        <div className="bd-manage-list" id={id} role="menu" aria-label={label} onKeyDown={onListKey}
          // focus leaving the menu closes it (Tab, Shift+Tab back to Manage, a click elsewhere), except while a pointer is
          // pressing Manage: that click closes the menu itself, and closing here first would let it open again
          onBlur={(e) => {
            if (e.currentTarget.contains(e.relatedTarget)) return;
            if (e.relatedTarget === button.current && pressing.current) return;
            setOpen(false);
          }}>
          {items.map((it) => (
            <button key={it.key} type="button" role="menuitem" tabIndex={-1} data-danger={it.danger ? "true" : undefined}
              onClick={() => { button.current?.focus(); setOpen(false); it.run(); }}>
              <strong>{it.label}</strong>
              {it.detail && <span>{it.detail}</span>}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
