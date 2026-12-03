import { useState } from "react";
import "./spaces/spaces.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Banner, Card, LoadState, Pill, useAsync, when } from "../settings/SettingsKit";
import BusinessPicker from "../settings/panels/BusinessPicker";
import { switchHint, switchText } from "../copy/liveSwitches";
import { failureNote, listOrNull } from "../copy/secondPerson";
import GuardDialog from "./GuardDialog";
import RequestList from "./RequestList";

// Live switches and per business "message only" (owner decisions D2 and R2; sql/zella_live_switches.sql).
// Turning OFF is one person (platform.configure or on call), with the word OFF and a reason: contain first (INC-1).
// Turning ON is two people: a request, then a yes from an owner or an approving admin who didn't ask, with the word ON.
// The database decides every one of these; this screen only asks, and shows a change only once the server confirms it.
const OFF = "OFF";
const ON = "ON";

function describe(r) {
  return r.key === "full_service" ? `Return ${r.business_name ?? "a removed business"} to full service` : `Turn on: ${switchText(r.key, true)}`;
}

export default function LiveSwitches() {
  const state = useAsync(() => callOwnerFunction("live_switches"), []);
  const [dialog, setDialog] = useState(null);
  const [notice, setNotice] = useState({ text: "", tone: "success" });
  const [cancelling, setCancelling] = useState(false);
  const [business, setBusiness] = useState("");
  const done = (text) => { setNotice({ text, tone: "success" }); state.reload(); };
  const cancel = async (r) => {
    if (cancelling) return;   // one cancel at a time; the buttons are disabled meanwhile
    setCancelling(true);
    try { await callOwnerFunction("live_switch_cancel", { id: r.id }); done("Request cancelled. Nothing was changed."); }
    catch (e) { setNotice({ text: `${e.message} ${failureNote(e)}`, tone: "error" }); }
    finally { setCancelling(false); }
  };

  return (
    <LoadState state={state}>{(d) => {
      // a list the server didn't send is shown as unavailable, never as "nothing" or "full service" (UX-1)
      const switches = listOrNull(d, "switches"), messageOnly = listOrNull(d, "message_only"), requests = listOrNull(d, "requests");
      const unavailable = (what) => <Banner tone="error">{what} couldn&apos;t be read. <button type="button" className="zs-link" onClick={state.reload}>Try again</button></Banner>;
      const waiting = new Set((requests ?? []).filter((r) => r.status === "requested").map((r) => `${r.key}:${r.business_id ?? ""}`));
      return (
        <>
          <Card title="Live switches" sub="Turning a switch off takes one person, the word OFF and a reason. Turning one on takes two people: a request, then a yes from an owner or an approving admin who didn't ask.">
            <Banner tone={notice.tone}>{notice.text}</Banner>
            {!d.can_turn_off && <Banner tone="warn">Your admin role can see these but not change them. Platform operations or on call can turn a switch off.</Banner>}
            {!switches ? unavailable("The switches") : <ul className="sp-switches">
              {switches.map((s) => (
                <li key={s.key} className="sp-switch">
                  <div className="sp-switch-text">
                    <strong title={switchHint(s.key)}>{switchText(s.key, s.on)}</strong>
                    <span>{s.set ? `Changed ${when(s.updated_at)}` : "Never set, so it is off"}</span>
                  </div>
                  <div className="sp-switch-side">
                    <Pill tone={s.on ? "success" : ""}>{s.on ? "On" : "Off"}</Pill>
                    {s.on && d.can_turn_off && (
                      <button type="button" className="owner-secondary-button op-small sp-quiet-danger" onClick={() => setDialog({ kind: "off", key: s.key })}>Turn off</button>
                    )}
                    {!s.on && waiting.has(`${s.key}:`) && <Pill tone="warning">Waiting for a second person</Pill>}
                    {!s.on && d.can_request && !waiting.has(`${s.key}:`) && (
                      <button type="button" className="owner-secondary-button op-small" onClick={() => setDialog({ kind: "request", key: s.key })}>Ask to turn on</button>
                    )}
                  </div>
                </li>
              ))}
            </ul>}
          </Card>

          <Card title="Message only" sub="A business in message only has its calls answered and messages taken. Its receptionist books nothing and changes nothing, and nothing goes out to its customers: no texts, emails or automatic callbacks. Returning it to full service takes two people.">
            {!messageOnly ? unavailable("The businesses in message only") : messageOnly.length ? (
              <ul className="sp-switches">
                {messageOnly.map((m) => (
                  <li key={m.business_id} className="sp-switch">
                    <div className="sp-switch-text">
                      <strong>{m.business_name}</strong>
                      <span>Message only since {when(m.since)}, by {m.set_by_email ?? "a former admin"}: {m.reason}</span>
                    </div>
                    <div className="sp-switch-side">
                      <Pill tone="warning">Message only</Pill>
                      {waiting.has(`full_service:${m.business_id}`) ? <Pill tone="warning">Waiting for a second person</Pill>
                        : d.can_request && <button type="button" className="owner-secondary-button op-small" onClick={() => setDialog({ kind: "request", businessId: m.business_id, name: m.business_name })}>Ask to return to full service</button>}
                    </div>
                  </li>
                ))}
              </ul>
            ) : <p className="zs-muted">Every business has its full service. Nothing is in message only.</p>}
            {d.can_turn_off && (
              <>
                <h4 className="sp-section-title">Put a business in message only</h4>
                <div className="sp-inline-form">
                  <BusinessPicker value={business} onChange={setBusiness} />
                  <button type="button" className="owner-secondary-button sp-quiet-danger" disabled={!business} onClick={() => setDialog({ kind: "off", businessId: business })}>Message only</button>
                </div>
              </>
            )}
          </Card>

          <Card title="Waiting for a second person" sub="Requests to turn something on. They expire after 2 days if nobody decides.">
            {!requests ? unavailable("The waiting requests") : <RequestList rows={requests} approver={d.approver} describe={describe} empty="Nothing is waiting." busy={cancelling}
              onDecide={(r, approve) => setDialog({ kind: "decide", r, approve })} onCancel={cancel} />}
          </Card>

          {dialog?.kind === "off" && (
            <GuardDialog tone="danger" icon="power_settings_new" word={OFF} confirmLabel={dialog.businessId ? "Switch to message only" : "Turn off now"}
              title={dialog.businessId ? "Put this business in message only" : `Turn off: ${switchText(dialog.key, true)}`}
              onClose={() => setDialog(null)}
              onConfirm={async ({ reason, word }) => {
                const r = await callOwnerFunction("live_switch_off", { key: dialog.key, businessId: dialog.businessId, confirm: word, reason });
                done(r?.changed === false ? "It was already off. Nothing changed." : dialog.businessId ? "The business is in message only now." : `${switchText(dialog.key, false)} now.`);
                setBusiness("");
              }}>
              <p>{dialog.businessId ? "Its receptionist keeps answering and taking messages, and stops booking, changing appointments and contacting customers." : "This stops it at once for every business."} Turning it back on takes two people.</p>
            </GuardDialog>
          )}
          {dialog?.kind === "request" && (
            <GuardDialog title={dialog.businessId ? `Ask to return ${dialog.name} to full service` : `Ask to turn on: ${switchText(dialog.key, true)}`} confirmLabel="Ask for approval"
              onClose={() => setDialog(null)}
              onConfirm={async ({ reason }) => {
                await callOwnerFunction("live_switch_request", { key: dialog.key, businessId: dialog.businessId, reason });
                done("Asked. Nothing changes until an owner or an approving admin who didn't ask approves it.");
              }}>
              <p>Say what was checked. An owner or an approving admin decides; you can&apos;t approve your own request.</p>
            </GuardDialog>
          )}
          {dialog?.kind === "decide" && (
            <GuardDialog title={dialog.approve ? describe(dialog.r) : "Reject this request"} tone={dialog.approve ? "" : "danger"} word={dialog.approve ? ON : ""}
              reasonRequired={!dialog.approve} reasonLabel={dialog.approve ? "Note (kept in the audit log)" : "Why not (kept in the audit log)"}
              confirmLabel={dialog.approve ? "Approve and turn on" : "Reject"} onClose={() => setDialog(null)}
              onConfirm={async ({ reason, word }) => {
                const r = await callOwnerFunction("live_switch_decide", { id: dialog.r.id, approve: dialog.approve, confirm: word, reason });
                done(r?.status === "applied" ? "Approved and on." : r?.status === "expired" ? "That request had expired. Nothing was changed." : "Rejected. Nothing was changed.");
              }}>
              <p>Asked by {dialog.r.requested_by_email}: {dialog.r.reason}</p>
              {dialog.approve && <p>This takes effect at once.</p>}
            </GuardDialog>
          )}
        </>
      );
    }}</LoadState>
  );
}
