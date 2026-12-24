import { createContext, useContext, useEffect, useMemo, useSyncExternalStore } from "react";
import { Button } from "@/components/ui/button";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { canWrite, writesOff } from "../clients/clientModel";
import { supabase } from "../supabase";
import { contactChoices, contactKeys } from "./contactChoices";

const Choices = createContext(null);
const NONE = { ask() {}, may: () => "unknown", failed: () => false, again() {}, subscribe: () => () => {}, version: () => 0 };
const HREF = { call: "tel:", sms: "sms:", email: "mailto:" };

// Around the business's pages. refreshKey: whatever says that something was saved, so an opt out just recorded is read again.
export function ContactChoices({ businessId, refreshKey, children }) {
  const store = useMemo(() => contactChoices(async (ids, numbers) => {
    const { data, error } = await supabase.rpc("zella_contact_choices", { p_business_id: businessId, p_customer_ids: ids, p_numbers: numbers });
    if (error) throw error;
    return data;
  }), [businessId]);
  useEffect(() => { store.forget(); }, [store, refreshKey]);
  return <Choices.Provider value={store}>{children}</Choices.Provider>;
}

// after someone's contact preferences were changed on this page
export const useForgetChoices = () => (useContext(Choices) ?? NONE).forget ?? (() => {});

// for a control that takes an address instead of a link; only beside useMayContact
export const contactHref = (channel, to) => `${HREF[channel]}${to}`;

// "yes", "no" or "unknown": only a yes shows a way to reach them. id: the customer; number: one that isn't on their page, or nobody's.
export function useMayContact(channel, { id, number } = {}) {
  const store = useContext(Choices) ?? NONE;
  const version = useSyncExternalStore(store.subscribe, store.version);
  useEffect(() => { store.ask(contactKeys({ id, number })); }, [store, id, number, version]);
  return store.may(contactKeys({ id, number }), channel);
}

// Why there is no way to reach them, in words. never: they asked not to be contacted at all, where the page knows it already
const WHAT = { call: "calls", sms: "texts", email: "emails" };
const NEVER = "This customer asked not to be contacted.";
export const optedOutOf = (what) => `This customer opted out of ${what}.`;
export function useContactReason(channel, { id, number, never } = {}) {
  const store = useContext(Choices) ?? NONE, may = useMayContact(channel, { id, number }), keys = contactKeys({ id, number });
  if (never) return { reason: NEVER };
  if (may === "yes") return {};
  if (may === "no") return { reason: optedOutOf(WHAT[channel]) };
  return store.failed(keys) ? { reason: "The contact preferences didn't load.", again: () => store.again() } : { reason: "Checking contact preferences." };
}

// A button that can't be used now, greyed out (owner, 24 Dec 2026). Pressing it says why, in a small popup above it; a screen reader hears it at once.
const OFF = "tw:bg-muted! tw:text-muted-foreground! tw:border-border! tw:shadow-none! tw:cursor-not-allowed!";
export function OffButton({ reason, again, className = "", children, "aria-label": label, ...props }) {
  return (
    <Popover>
      <PopoverTrigger asChild>
        <button {...props} type="button" aria-disabled="true" aria-label={label && `${label}. ${reason}`} className={`${className} ${OFF}`} onClick={(e) => e.stopPropagation()}>{children}{!label && <span className="tw:sr-only">. {reason}</span>}</button>
      </PopoverTrigger>
      <PopoverContent side="top" collisionPadding={8} onClick={(e) => e.stopPropagation()} className="zv tw:z-[120] tw:flex tw:w-auto tw:max-w-64 tw:flex-col tw:gap-2 tw:px-3 tw:py-2 tw:text-sm">
        <p role="status" className="tw:m-0">{reason}</p>
        {again && <Button variant="outline" onClick={again}>Try again</Button>}
      </PopoverContent>
    </Popover>
  );
}

// Opens the team member's own phone or mail app, where nothing is checked any more: so it is a link only once the database said they may be reached
// that way (NN-8), and until then, or when they opted out, the same button greyed out. to: the number or address; without one there is no button.
export function ContactLink({ channel, to, id, number, never, children, onClick, ...props }) {
  const { reason, again } = useContactReason(channel, { id, number, never });
  if (!to) return null;
  return reason ? <OffButton {...props} reason={reason} again={again}>{children}</OffButton> : <a {...props} onClick={onClick} href={`${HREF[channel]}${to}`}>{children}</a>;
}

// Message: opens a message here, where the server checks again. Greyed out when they turned off every way to write to them
export function MessageButton({ person, children, onClick, ...props }) {
  const off = writesOff(person);
  if (canWrite(person)) return <Button {...props} onClick={onClick}>{children}</Button>;
  return off ? <Button asChild {...props}><OffButton reason={off === "all" ? NEVER : optedOutOf(off)}>{children}</OffButton></Button> : null;
}
