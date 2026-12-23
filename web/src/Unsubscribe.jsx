import { useEffect, useRef, useState } from "react";
import "./OwnerDashboard.css";
import "./OwnerPages.css";
import { supabase } from "./supabase";
import { afterLookup, afterSave, unsubscribeCode } from "./unsubscribeLink.js";

// Page opened from the unsubscribe link at the bottom of marketing emails (/u/<code>).
// The customer isn't signed in. The private code in the link identifies one person at one business.
export default function Unsubscribe() {
  const token = unsubscribeCode(window.location.pathname);
  const [state, setState] = useState(token ? "ready" : "invalid");
  const [business, setBusiness] = useState("");
  // once the person presses Unsubscribe, a late answer from the lookup must not replace the save's result
  const saving = useRef(false);
  // the answer replaces what was there, the pressed button included: its heading takes the focus, so a keyboard or screen
  // reader user is taken to it (never on the first view, and not while the question itself is shown)
  const heading = useRef(null);
  const seen = useRef(state);
  useEffect(() => {
    if (seen.current === state) return;
    seen.current = state;
    if (state !== "ready" && state !== "working") heading.current?.focus();
  }, [state]);

  useEffect(() => {
    if (!token) return;
    supabase.rpc("zella_unsubscribe_lookup", { p_token: token }).then(({ data, error }) => {
      if (saving.current) { if (data?.ok) setBusiness((b) => b || data.business || ""); return; }
      setState(afterLookup({ data, error }));
      if (!error && data?.ok) setBusiness(data.business || "");
    });
  }, [token]);

  async function confirm() {
    saving.current = true;
    setState("working");
    const { data, error } = await supabase.rpc("zella_unsubscribe_email", { p_token: token });
    const next = afterSave({ data, error });
    if (next === "done") setBusiness(data.business || business);
    if (next === "expired") setBusiness("");
    setState(next);
  }

  return (
    <main className="cp-page">
      <section className="cp-card" aria-live="polite">
        {business && <div className="cp-brand"><span>{business}</span></div>}
        {state === "invalid" && (<><div className="cp-icon">!</div><h1 ref={heading} tabIndex={-1}>This link isn't valid</h1><p>It may be incomplete or too old. Please open the full link from your newest email, or contact the business and ask to be removed.</p></>)}
        {state === "expired" && (<><div className="cp-icon">!</div><h1 ref={heading} tabIndex={-1}>This link is too old</h1><p>It can no longer stop emails, so nothing was changed. To stop them, open the unsubscribe link in a newer email, or contact the business and ask to be removed.</p></>)}
        {state === "unreachable" && (<><h1 ref={heading} tabIndex={-1}>We can't reach Zella Voice right now</h1><p>Your link looks fine. Please try again in a few minutes, or reply to the email and ask to be removed.</p><button type="button" className="owner-primary-button cp-button" onClick={() => window.location.reload()}>Try again</button></>)}
        {state === "busy" && (<><h1 ref={heading} tabIndex={-1}>Stop marketing emails?</h1><p>This link was opened many times in a short while, so we can't show the business name right now. You can still unsubscribe.</p><button type="button" className="owner-primary-button cp-button" onClick={confirm}>Unsubscribe</button></>)}
        {state === "error" && (<><h1 ref={heading} tabIndex={-1}>Something went wrong</h1><p>Please try again, or reply to the email and ask to be removed.</p><button type="button" className="owner-primary-button cp-button" onClick={confirm}>Try again</button></>)}
        {(state === "ready" || state === "working") && (
          <>
            <h1>Stop marketing emails?</h1>
            <p>{business ? `You will no longer get marketing emails from ${business}.` : "You will no longer get marketing emails."} Messages about your own bookings can still reach you.</p>
            <button type="button" className="owner-primary-button cp-button" disabled={state === "working"} onClick={confirm}>
              {state === "working" ? "Saving…" : "Unsubscribe"}
            </button>
          </>
        )}
        {state === "done" && (<><div className="cp-icon ok">✓</div><h1 ref={heading} tabIndex={-1}>You're unsubscribed</h1><p>{business || "The business"} won't send you marketing emails any more.</p></>)}
      </section>
    </main>
  );
}
