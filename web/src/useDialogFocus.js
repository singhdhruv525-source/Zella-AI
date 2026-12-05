import { Children, cloneElement, useEffect, useRef } from "react";
import { createLayers } from "./ui/popupLogic.js";

// Keyboard behaviour every dialog needs: focus moves into it when it opens (the element marked data-autofocus, or
// the first control), Tab and Shift+Tab stay inside it, Escape closes it (unless busy), and focus goes back to the
// control that opened it when it closes. Returns the ref for the dialog element.
const FOCUSABLE = 'a[href], button:not([disabled]), input:not([disabled]):not([type="hidden"]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

// A control Tab may land on: not disabled by itself or by a disabled fieldset around it (the attribute selectors above
// can't see the fieldset), and shown, unless it already has focus.
export const focusable = (el, doc = typeof document !== "undefined" ? document : null) =>
  !el.matches?.(":disabled") && (el.offsetParent !== null || el === doc?.activeElement);

// Open dialogs, newest last: only the topmost one handles Tab and Escape, so a confirmation opened over a drawer
// keeps the keyboard and the drawer underneath doesn't pull focus back out of it. Shared with every Popup (ui/).
const OPEN = createLayers();

// Controls outside a dialog that stay in its Tab order: an element marked data-dialog-companion (the Undo toast), so
// an Undo still in its time can be reached from the keyboard while a dialog or sheet is open.
export function companionControls(doc = typeof document !== "undefined" ? document : null) {
  if (!doc) return [];
  return [...doc.querySelectorAll("[data-dialog-companion]")]
    .flatMap((el) => [...el.querySelectorAll(FOCUSABLE)])
    .filter((el) => focusable(el, doc));
}

// Tab and Shift+Tab inside a dialog: through its own controls `list`, then the companion controls, then back round.
// Focus anywhere else (outside, or on the dialog box itself) goes to the first, or with Shift the last. Shared by every dialog with its own Tab handling.
export function trapTab(event, box, list, doc = document) {
  const all = [...list, ...companionControls(doc).filter((el) => !list.includes(el))];
  if (!all.length) { event.preventDefault(); box?.focus?.(); return; }
  // moved here, not left to the browser: a dialog and the toast can sit anywhere in the page's order
  event.preventDefault();
  const at = all.indexOf(doc.activeElement);
  if (at < 0) { (event.shiftKey ? all[all.length - 1] : all[0]).focus(); return; }
  all[(at + (event.shiftKey ? all.length - 1 : 1)) % all.length].focus();
}

// For the shared sheet and the CRM's centred dialog (owner, 4 Dec 2026; UX-17): focus goes to the dialog itself, not
// its first control (a sheet's drag handle, a Close button). Focus moved by code shows the browser's focus ring, so a tap
// or a click would otherwise open the dialog with a ring on that control. An element marked data-autofocus still wins;
// keyboard users Tab from the dialog to its controls, which show their ring as usual.
export const dialogBoxFocus = (box) => box?.querySelector?.("[data-autofocus]") ?? box ?? null;

// `initial(box, items)` may choose the control that takes focus when it opens (Popup: the safe button of a danger
// dialog, else the first field); without it, the element marked data-autofocus, else the first control.
export function useDialogFocus(onClose, busy = false, { initial = null } = {}) {
  const ref = useRef(null);
  const close = useRef(onClose);
  const isBusy = useRef(busy);
  const pick = useRef(initial);
  // the control that opened the dialog, read on the first render: before an autoFocus inside the dialog moves focus
  const openerRef = useRef(undefined);
  if (openerRef.current === undefined) openerRef.current = typeof document !== "undefined" ? document.activeElement : null;
  close.current = onClose;
  isBusy.current = busy;

  useEffect(() => {
    const opener = openerRef.current;
    const box = ref.current;
    const items = () => [...(box?.querySelectorAll(FOCUSABLE) ?? [])].filter((el) => focusable(el));
    ((pick.current ? pick.current(box, items()) : null) ?? box?.querySelector("[data-autofocus]") ?? items()[0] ?? box)?.focus?.();

    const me = {};
    OPEN.open(me);
    const onKey = (event) => {
      if (!OPEN.isTop(me)) return;   // another dialog is open on top of this one
      if (event.key === "Escape") {
        // the top dialog owns Escape: while it is busy it stays open, and the key never reaches the page or a
        // dialog underneath (which would close that one instead)
        if (close.current) {
          event.stopPropagation();
          if (!isBusy.current) close.current();
        }
        return;
      }
      if (event.key !== "Tab" || !box) return;
      trapTab(event, box, items());
    };
    document.addEventListener("keydown", onKey, true);
    return () => {
      document.removeEventListener("keydown", onKey, true);
      OPEN.close(me);
      if (opener && typeof opener.focus === "function" && document.contains(opener)) opener.focus();
    };
  }, []);

  return ref;
}

// The same for a dialog written inline: wraps its one element and gives it the ref. `onClose` may be null when the
// page already handles Escape itself (focus still moves in, stays in and goes back).
export function DialogFocus({ onClose = null, busy = false, children }) {
  const ref = useDialogFocus(onClose, busy);
  return cloneElement(Children.only(children), { ref, tabIndex: -1 });
}
