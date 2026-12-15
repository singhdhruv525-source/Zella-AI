// Create a business, step 3's Texting registration (owner, 14 Dec 2026: "you build 10dlc in step 3"; approved mock-up
// create-texting; D-303). US phone networks register every business that texts customers. Most of it comes from step 1;
// the admin fills the gaps and asks to submit; a second Zella Voice owner approves. Nothing here is sent to Telnyx: until
// the submission is built behind its switch, the Zella Voice team submits by hand. The database checks every field and
// who may decide (sql/zella_texting_details.sql); this screen only shows it (UX-3).
import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { callOwnerFunction } from "./api";
import { KitField as Field } from "./kitField";
import { NumberSteps } from "./NumberOrderPanel";
import { afterAsk, decisionView, newTaxId, savedTaxIdWords, taxIdShown, textingStages, textingTaxProblem } from "./textingSteps.js";
import { einPrefixProblem } from "./einPrefixes.js";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";

const TYPES = [["", "Choose…"], ["sole_proprietor", "Sole proprietor"], ["llc", "Limited liability company"], ["corporation", "Corporation"],
  ["partnership", "Partnership"], ["nonprofit", "Nonprofit"]];
const USES = [["appointments", "Appointment confirmations and reminders"], ["replies", "Replies to customers who text"], ["missed_calls", "Missed call texts"]];

export function TextingStep({ value, onChange, business, businessId, info, onInfo }) {
  const details = info?.details ?? null;
  const locked = ["waiting_approval", "approved_to_submit"].includes(details?.request_status);
  const [me, setMe] = useState(undefined);   // the signed in admin: undefined while looked up, null when that failed
  const [busy, setBusy] = useState("");
  const [said, setSaid] = useState({ text: "", bad: false });
  const [reason, setReason] = useState("");
  const [replacing, setReplacing] = useState(false);   // the saved tax ID is shown masked until it is replaced
  // while asking or deciding is on its way the fields can't change, so the answer never meets edits it didn't carry
  // (CodeAnt 4921744002); a failure unlocks them with what was typed
  const frozen = locked || Boolean(busy);
  const view = decisionView(details, me);
  const set = (k) => (e) => onChange({ ...value, [k]: e.target.value });
  const setUse = (k, on) => onChange({ ...value, useCases: on ? [...new Set([...value.useCases, k])] : value.useCases.filter((u) => u !== k) });

  useEffect(() => { supabase.auth.getUser().then(({ data }) => setMe(data?.user?.id ?? null)).catch(() => setMe(null)); }, []);

  async function ask() {
    if (textingTaxProblem(value)) return setSaid({ text: `${textingTaxProblem(value)} Nothing was saved.`, bad: true });
    setBusy("ask"); setSaid({ text: "", bad: false });
    const sent = value;
    try {
      const r = await callOwnerFunction("setup_save_texting", { businessId, texting: { ...sent, askToSubmit: true } });
      const next = afterAsk(info, sent, r);
      onInfo(next.info, next.saved, sent);
      setReplacing(false);
      setSaid({ text: "Asked to submit. A second Zella Voice owner decides next.", bad: false });
    } catch (err) { setSaid({ text: err.message, bad: true }); } finally { setBusy(""); }
  }
  async function decide(approve) {
    setBusy(approve ? "approve" : "decline"); setSaid({ text: "", bad: false });
    const { data, error } = await supabase.rpc("zella_admin_texting_request_decide", { p_business: businessId, p_approve: approve, p_reason: reason });
    setBusy("");
    if (error) {
      const words = { SECOND_PERSON_REQUIRED: "A second Zella Voice owner must decide, not the one who asked.", NOT_ALLOWED: "Your admin role can't decide texting registrations.",
        REASON_REQUIRED: "Write why it's declined, 5 to 300 characters.", NOTHING_TO_DECIDE: "This request was already decided. Reload to see the decision." };
      return setSaid({ text: `${words[error.message] ?? "The decision wasn't saved. Try again."} Nothing was changed.`, bad: true });
    }
    onInfo({ ...info, details: { ...(details ?? {}), request_status: data.requestStatus, decline_reason: approve ? null : reason } });
    setSaid({ text: approve ? "Approved. The Zella Voice team submits it to the phone networks." : "Declined. The details can be changed and asked again.", bad: false });
  }

  if (info === null) {
    return <p className="wiz-note" title="Needs sql/zella_texting_details.sql">Texting registration isn't switched on for Zella Voice yet. Setup can be finished without it; texts stay off until it is approved.</p>;
  }
  // the saved details couldn't be read: a blank form, saved, would write over them (CodeAnt 4921442135)
  if (info?.readFailed) {
    return <p className="wiz-note" role="alert">The texting details couldn't be read; nothing is shown so nothing is overwritten. Reload the page to try again.</p>;
  }
  const address = [business.addressLine1, business.city, [business.state, business.postalCode].filter(Boolean).join(" ")].filter((x) => String(x ?? "").trim()).join(", ");
  return (
    <div className="owner-form-grid">
      <Field label="Legal name" hint="Exactly as on the tax records. From step 1" bare>
        <p className="tw:m-0 tw:min-h-11 tw:flex tw:items-center tw:text-sm">{business.legalName?.trim() || "Not given yet: add it in step 1"}</p>
      </Field>
      <Field label="Business type and tax ID" hint="A sole proprietor registers without a tax ID, with lower limits" bare>
        <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2">
          <NativeSelect aria-label="Business type" value={value.businessType} onChange={set("businessType")} disabled={frozen}>
            {TYPES.map(([k, l]) => <NativeSelectOption key={k} value={k}>{l}</NativeSelectOption>)}
          </NativeSelect>
          {/* a sole proprietor registers without a tax ID: no field, and none is sent (owner, 15 Dec 2026, D-304) */}
          {taxIdShown(value.businessType) && (savedTaxIdWords(details) && !replacing && !value.taxId
            ? (
              <div className="tw:flex tw:min-h-11 tw:items-center tw:gap-2 tw:text-sm">
                <span>Tax ID (EIN): {savedTaxIdWords(details)}</span>
                {!frozen && <Button type="button" variant="outline" size="sm" onClick={() => setReplacing(true)}>Replace</Button>}
              </div>
            )
            : (
              <div className="tw:flex tw:items-center tw:gap-2">
                <Input aria-label="Tax ID (EIN)" placeholder={savedTaxIdWords(details) ? "New tax ID, 12-3456789" : "12-3456789"} inputMode="numeric"
                  value={value.taxId} onChange={(e) => onChange({ ...value, taxId: e.target.value, einConfirmed: false })} disabled={frozen}
                  aria-invalid={Boolean(einPrefixProblem(value.taxId))} />
                {savedTaxIdWords(details) && !frozen && (
                  <Button type="button" variant="ghost" size="sm" onClick={() => { setReplacing(false); onChange({ ...value, taxId: "", einConfirmed: false }); }}>Keep saved</Button>
                )}
              </div>
            ))}
        </div>
        {taxIdShown(value.businessType) && einPrefixProblem(value.taxId) && <p className="tw:m-0 tw:text-sm tw:text-destructive" role="alert">{einPrefixProblem(value.taxId)} Check the number on the business's IRS letter.</p>}
        {/* a new tax ID needs the admin's tick; a kept one doesn't (D-304) */}
        {taxIdShown(value.businessType) && newTaxId(value.taxId) && (
          <label className={`wiz-tick ${value.einConfirmed === true ? "checked" : ""}`}>
            <input type="checkbox" required checked={value.einConfirmed === true} disabled={frozen} onChange={(e) => onChange({ ...value, einConfirmed: e.target.checked })} />
            <span>This is the business's EIN from its IRS letter, not a personal Social Security number.</span>
          </label>
        )}
      </Field>
      <Field label="Address and website" hint="From step 1" bare>
        <p className="tw:m-0 tw:min-h-11 tw:flex tw:items-center tw:text-sm">{[address || "No address yet: add it in step 1", business.website?.trim()].filter(Boolean).join(" · ")}</p>
      </Field>
      <Field label="Texts it sends" hint="From the automations chosen in setup" bare>
        <div className="tw:flex tw:flex-col tw:gap-2">
          {USES.map(([k, l]) => (
            <label key={k} className={`wiz-tick ${value.useCases.includes(k) ? "checked" : ""}`}>
              <input type="checkbox" checked={value.useCases.includes(k)} disabled={frozen} onChange={(e) => setUse(k, e.target.checked)} /><span>{l}</span>
            </label>
          ))}
          <label className="wiz-tick is-later"><input type="checkbox" disabled /><span>Offers and promotions</span></label>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Offers need each customer's own yes and a separate registration; off at launch.</p>
        </div>
      </Field>
      <Field label="How customers agree" hint="Written for you from the business's setup">
        <Textarea rows={2} value={value.optIn} onChange={set("optIn")} disabled={frozen} maxLength={500} />
      </Field>
      <Field label="Sample text" hint="It must name the business and say STOP to opt out">
        <Textarea rows={2} value={value.sampleText} onChange={set("sampleText")} disabled={frozen} maxLength={320} />
      </Field>
      <Field label="Registration status" hint="Each stage is recorded with who did it" bare>
        <div className="tw:flex tw:flex-col tw:gap-3">
          <NumberSteps steps={textingStages(details, info?.registration, business)} />
          {!locked && <Button type="button" variant="outline" className="tw:self-start" disabled={Boolean(busy)} onClick={ask}>{busy === "ask" ? "Sending…" : "Save and ask to submit"}</Button>}
          {view === "asker" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Waiting for a second Zella Voice owner. The one who asked can't approve it.</p>}
          {view === "checking" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Checking who asked…</p>}
          {view === "unknown" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Waiting for a second Zella Voice owner. Reload the page to approve or decline it.</p>}
          {view === "decide" && (
              <div className="tw:flex tw:flex-col tw:gap-2">
                <Input aria-label="Why it's declined" placeholder="Why it's declined (only to decline)" value={reason} onChange={(e) => setReason(e.target.value)} maxLength={300} />
                <div className="tw:flex tw:flex-wrap tw:gap-2">
                  <Button type="button" disabled={Boolean(busy)} onClick={() => decide(true)}>{busy === "approve" ? "Approving…" : "Approve to submit"}</Button>
                  <Button type="button" variant="outline" disabled={Boolean(busy)} onClick={() => decide(false)}>{busy === "decline" ? "Declining…" : "Decline"}</Button>
                </div>
              </div>
            )}
          {said.text && <p role={said.bad ? "alert" : "status"} className={`tw:m-0 tw:text-sm ${said.bad ? "tw:text-destructive" : "tw:text-muted-foreground"}`}>{said.text}</p>}
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Submitting needs a second Zella Voice owner's approval; Telnyx's fees are shown to them first.</p>
        </div>
      </Field>
    </div>
  );
}
