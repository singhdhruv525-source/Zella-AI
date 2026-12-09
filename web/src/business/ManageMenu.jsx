// The Manage menu in a business's page header: the lifecycle actions (suspend or reactivate, cancel at the end of the
// month or undo it), which used to sit in a card at the bottom of the Overview tab. Each choice opens the page's
// existing confirm dialog with a reason; the server checks businesses.lifecycle again.
// Keyboard (WAI-ARIA menu button): Enter, Space or Arrow Down opens it on the first item; Arrow keys, Home and End move;
// Escape closes it and puts focus back on the button; moving focus out, a click outside or a choice closes it.
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Icon } from "../BusinessUI";
import { menuTop, tabKeyTarget } from "./tabs";

const MOVE = { ArrowDown: "ArrowRight", ArrowUp: "ArrowLeft", Home: "Home", End: "End" };

// items: [{ key, label, detail, danger, run }]; id and label name the menu when a page has more than one.
// icon: the table row overflow (DESIGN_SYSTEM Tables: one .sm action plus an icon only more_horiz button with an
// aria-label, #697). The button is then the 32px icon button named by label, and the menu is placed from the button's
// position on screen, drawn at the end of the page (a portal, fixed), so a table that scrolls inside itself (or a card
// that makes its own layer) never cuts it off or moves it; scrolling the page closes it.
// text: the button's word (Manage; the CRM page system's overflow says More).
export default function ManageMenu({ items, disabled, id = "bd-manage-list", label = "Manage this business", icon = false, text = "Manage" }) {
  const [open, setOpen] = useState(false);
  const [at, setAt] = useState(null);
  const box = useRef(null);
  const list = useRef(null);
  const inside = (t) => Boolean(box.current?.contains(t) || list.current?.contains(t));
  const button = useRef(null);
  const pressing = useRef(false);   // a pointer is pressing Manage: its own click will close the menu
  const entries = () => [...(list.current?.querySelectorAll("[role=menuitem]") ?? [])];
  useEffect(() => {
    if (!open) return undefined;
    const away = (e) => { if (!inside(e.target)) setOpen(false); };
    const key = (e) => { if (e.key === "Escape") { setOpen(false); button.current?.focus(); } };
    const moved = (e) => { if (!inside(e.target)) setOpen(false); };
    document.addEventListener("mousedown", away);
    document.addEventListener("keydown", key);
    if (icon) { window.addEventListener("scroll", moved, true); window.addEventListener("resize", moved); }
    entries()[0]?.focus({ preventScroll: true });   // never scrolls, so the row menu (closed by a scroll) stays open
    return () => {
      document.removeEventListener("mousedown", away); document.removeEventListener("keydown", key);
      window.removeEventListener("scroll", moved, true); window.removeEventListener("resize", moved);
    };
  }, [open, icon]);
  const toggle = () => {
    if (icon && !open && button.current) {
      const b = button.current.getBoundingClientRect();
      setAt({ top: b.bottom + 4, right: Math.max(8, window.innerWidth - b.right), button: { top: b.top, bottom: b.bottom } });
    }
    setOpen((o) => !o);
  };
  // once the row menu is drawn its height is known: it moves above its button, or inside the window, when it wouldn't
  // fit below (CodeAnt on #697; menuTop in tabs.js), before the browser paints it
  useLayoutEffect(() => {
    if (!icon || !open || !at?.button || !list.current) return;
    const top = menuTop(at.button, list.current.getBoundingClientRect().height, window.innerHeight);
    if (top !== at.top) setAt((a) => ({ ...a, top }));
  }, [icon, open, at]);
  const onListKey = (e) => {
    const list = entries();
    const at = list.indexOf(document.activeElement);
    const next = MOVE[e.key] ? tabKeyTarget(MOVE[e.key], Math.max(at, 0), list.length) : null;
    if (next === null) return;
    e.preventDefault();
    list[next]?.focus();
  };
  if (!items.length) return null;
  const menuList = (
        <div ref={list} className="bd-manage-list" id={id} role="menu" aria-label={label} onKeyDown={onListKey}
          style={icon && at ? { position: "fixed", top: at.top, right: at.right } : undefined}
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
  );
  return (
    <div className={icon ? "bd-manage-menu bd-row-menu" : "bd-manage-menu"} ref={box}>
      <button ref={button} type="button" className={icon ? "owner-secondary-button sm bd-row-more" : "owner-secondary-button"}
        aria-label={icon ? label : undefined} aria-haspopup="menu" aria-expanded={open} aria-controls={id}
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
        onClick={() => { pressing.current = false; toggle(); }}
        onKeyDown={(e) => { if (e.key === "ArrowDown" && !open) { e.preventDefault(); toggle(); } }}>
        {icon ? <Icon name="more_horiz" size="sm" /> : <>{text} <Icon name="expand_more" size="sm" /></>}
      </button>
      {open && (icon ? createPortal(menuList, document.body) : menuList)}
    </div>
  );
}
