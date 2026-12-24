import { createContext, useContext, useEffect, useMemo, useSyncExternalStore } from "react";
import { supabase } from "../supabase";
import { contactChoices, contactKeys } from "./contactChoices";

const Choices = createContext(null);
const NONE = { ask() {}, may: () => "unknown", subscribe: () => () => {}, version: () => 0 };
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

// Opens the team member's own phone or mail app, where nothing is checked any more: so it is there only once the database said they may be reached
// that way (NN-8). to: the number or address. otherwise: shown instead when they opted out.
export function ContactLink({ channel, to, id, number, otherwise = null, children, ...props }) {
  const may = useMayContact(channel, { id, number });
  if (!to) return null;
  return may === "yes" ? <a {...props} href={`${HREF[channel]}${to}`}>{children}</a> : may === "no" ? otherwise : null;
}
