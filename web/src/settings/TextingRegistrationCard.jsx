import { useState } from "react";
import { supabase } from "../supabase";
import { Banner, Card, Confirm, Facts, LinkRows, Loading, Pill, useAsync, when } from "./SettingsKit";
import { canSendAgain, customerState, customerTextsFact, registrationLoadProblem, registrationView, requestOpenMessage, sendAgainError, sentAgainMessage, REGISTRATION_INTRO, SEND_AGAIN_CONFIRM } from "../textingRegistration.js";

// Settings > SMS, email and messages > Messaging setup: the business's texting registration (US 10DLC, owner decision D1)
// with what the carriers said and "Send it again" for owners and admins (M10 "Fix the registration", owner decision
// D-93). The Zella Voice team resubmits by hand; nothing here calls a provider or says it was resubmitted.
// Phone layout (D-82): the state as a word, the carriers' words, what happens next, then one full width action and a
// secondary link, studied from UXKIN references Tinder "Learning about photo verification" (j_9BZCaowERtNA: explain
// how it works before the action, with a quieter second choice) and Napper "Manage a subscription" (j_ayoyDk5Uvrdj).
// Patterns only, nothing copied.

async function loadRegistration(businessId) {
  // only the columns the card shows: members may not read the request's note or who asked (owners and admins only,
  // sql/zella_texting_registration_send_again.sql); the web build is deployed after that file (docs/admin/DEPLOY_ORDER.md)
  const { data, error } = await supabase.from("texting_registrations")
    .select("status, rejection_reason, rejected_at, submitted_at, approved_at, fix_requested_at, fix_requested_for, rejection_seq, fix_requested_seq")
    .eq("business_id", businessId).maybeSingle();
  if (error) throw new Error(registrationLoadProblem(error).text);
  if (!data || data.status !== "approved") return data ?? null;
  // a customer text goes only from the business's own active number (sql/zella_texting_sender.sql, no_own_number), and
  // only while Zella Voice texting is switched on (sms_live), so an approved registration alone never reads as "sent"
  // (CodeAnt on #276). Asked of the server, never read from business_phone_numbers: row security there hides the
  // numbers from a member who set up two step sign in and hasn't used it, and an empty answer isn't "no number".
  // Unknown (null) when the answer couldn't be read.
  const { hasNumber, live } = await supabase.rpc("zella_texting_customer_state", { p_business: businessId }).then(customerState, () => customerState(null));
  return { ...data, has_number: hasNumber, texts_live: live };
}

const TONE = { approved: "success", rejected: "warning", submitted: "info" };

export default function TextingRegistrationCard({ w, onGo }) {
  const state = useAsync(() => loadRegistration(w.id), [w.id]);
  const [asking, setAsking] = useState(false);
  const [done, setDone] = useState("");
  const may = canSendAgain(w.role);
  return (
    <Card title="Texting registration" sub={REGISTRATION_INTRO}>
      {done && <Banner tone="success">{done}</Banner>}
      {state.error ? (
        <Banner tone="error">{state.error} <button type="button" className="zs-link" onClick={() => { setDone(""); state.reload(); }}>Try again</button></Banner>
      ) : state.loading && !state.data ? <Loading /> : (() => {
        const row = state.data; const v = registrationView(row);
        return (
          <div className="zs-texting-reg">
            <Pill tone={TONE[v.status] ?? ""}>{v.label}</Pill>
            {v.status === "not_started" && <p className="zs-muted">The Zella Voice team registers your business with the carriers. Nothing for you to do yet.</p>}
            {v.status === "submitted" && <Facts rows={[["Sent to the carriers", when(row.submitted_at)], ["Texts to customers", customerTextsFact(v.status, null)]]} />}
            {v.status === "approved" && <Facts rows={[["Approved", when(row.approved_at)], ["Texts to customers", customerTextsFact(v.status, row.has_number ?? null, row.texts_live ?? null)]]} />}
            {v.status === "rejected" && (
              <>
                <div className="zs-texting-said" role="note"><strong>What the carriers said</strong><span>{v.carriersSaid || "Zella Voice has the details. Ask support."}</span><small>{when(row.rejected_at)}</small></div>
                {v.requestOpen ? (
                  <Banner tone="info">{requestOpenMessage(when(row.fix_requested_at))}</Banner>
                ) : may ? (
                  <>
                    <ol className="zs-texting-steps">
                      <li><strong>Fix what the carriers asked for</strong><span>Most changes are in your business information: legal name, website, address.</span></li>
                      <li><strong>Tap Send it again</strong><span>The Zella Voice team checks it and resubmits it to the carriers.</span></li>
                      <li><strong>The result shows here</strong><span>Calls aren't affected while you wait.</span></li>
                    </ol>
                    <button type="button" className="zs-btn primary zs-texting-action" onClick={() => { setDone(""); setAsking(true); }}>Send it again</button>
                    {onGo && <LinkRows rows={[{ title: "Check your business information", detail: "Business profile", label: "Open", onClick: () => onGo("settings/profile/info") }]} />}
                  </>
                ) : <p className="zs-muted">An owner or admin can fix it and send it again.</p>}
              </>
            )}
          </div>
        );
      })()}
      {asking && (
        <Confirm title="Send your texting registration again?" confirmLabel="Send it again" onClose={() => setAsking(false)}
          onConfirm={async () => {
            const { data, error } = await supabase.rpc("zella_texting_registration_send_again", { p_business: w.id, p_note: null });
            if (error) throw new Error(sendAgainError(error));
            setDone(sentAgainMessage(data));
            state.reload();
          }}>
          <p>{SEND_AGAIN_CONFIRM}</p>
        </Confirm>
      )}
    </Card>
  );
}
