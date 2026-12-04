import { useState } from "react";
import "./spaces/spaces.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Banner, Card, Field, LoadState, Pill, useAsync, when } from "../settings/SettingsKit";
import { settingLabel } from "../copy/settingLabels";
import { aiDecideOutcome, evalState, failureNote, listOrNull } from "../copy/secondPerson";
import GuardDialog from "./GuardDialog";
import RequestList from "./RequestList";

// AI model settings (owner decision E4; rules AI-15, AI-16, AI-19; sql/zella_ai_model_gate.sql). A value is chosen
// from the owner's allowed list, never typed; a change is a request that applies only when a Zella Voice owner who
// didn't ask approves it AND a recorded evaluation run for that value passed. There is no evaluation runner yet, so
// every request reads "Needs a passing evaluation" and can't be applied. The database refuses it regardless.
const shown = (v) => (v === null || v === undefined ? "Not set" : typeof v === "string" ? v : JSON.stringify(v));

// onChanged: the page around it reads the settings too, so it is told when a change applied (review 6182355085)
export default function AiModelGate({ onChanged } = {}) {
  const state = useAsync(() => callOwnerFunction("ai_models"), []);
  const [choice, setChoice] = useState({});
  const [dialog, setDialog] = useState(null);
  const [notice, setNotice] = useState({ text: "", tone: "success" });
  const [cancelling, setCancelling] = useState(false);
  const [add, setAdd] = useState({ key: "voice_llm_model", value: "" });
  const done = (text) => { setNotice({ text, tone: "success" }); state.reload(); };
  const cancel = async (r) => {
    if (cancelling) return;   // one cancel at a time; the buttons are disabled meanwhile
    setCancelling(true);
    try { await callOwnerFunction("ai_model_cancel", { id: r.id }); done("Request cancelled. Nothing was changed."); }
    catch (e) { setNotice({ text: `${e.message} ${failureNote(e)}`, tone: "error" }); }
    finally { setCancelling(false); }
  };

  return (
    <LoadState state={state}>{(d) => {
      // a list the server didn't send is unavailable, never "Nothing is waiting" (UX-1)
      const requests = listOrNull(d, "requests");
      const waiting = new Set((requests ?? []).filter((r) => r.status === "requested").map((r) => r.key));
      const rows = (requests ?? []).map((r) => {
        const ev = evalState(r.eval_state);
        return { ...r, blocked: r.status === "requested" && r.eval_state !== "passed" ? ev.text : "",
          extra: r.status === "requested" ? <span><Pill tone={ev.tone}>{ev.text}</Pill></span> : null };
      });
      return (
        <>
          <Card title="AI models" sub="Each model comes from the allowed list and changes only after a passing evaluation and a Zella Voice owner's approval. A change reaches every business at once.">
            <Banner tone={notice.tone}>{notice.text}</Banner>
            {!d.can_request && <Banner tone="warn">Your admin role can see these but not ask to change them.</Banner>}
            <ul className="sp-switches">
              {d.settings.map((s) => {
                const others = s.choices.filter((c) => c.value !== s.value);
                const picked = choice[s.key] ?? "";
                return (
                  <li key={s.key} className="sp-switch">
                    <div className="sp-switch-text">
                      <strong>{settingLabel(s.key)}</strong>
                      <span>In use: {shown(s.value)}{s.updated_at ? `, since ${when(s.updated_at)}` : ""}</span>
                    </div>
                    <div className="sp-switch-side">
                      {waiting.has(s.key) ? <Pill tone="warning">Waiting for a second person</Pill>
                        : d.can_request && (others.length ? (
                          <>
                            <select className="zs-input" aria-label={`New value for ${settingLabel(s.key)}`} value={picked} onChange={(e) => setChoice({ ...choice, [s.key]: e.target.value })}>
                              <option value="">Choose from the allowed list…</option>
                              {others.map((c) => <option key={c.value} value={c.value}>{c.value} ({evalState(c.eval_state).text.toLowerCase()})</option>)}
                            </select>
                            <button type="button" className="owner-secondary-button op-small" disabled={!picked} onClick={() => setDialog({ kind: "request", key: s.key, value: picked })}>Ask to change</button>
                          </>
                        ) : <span className="zs-muted">No other value on the allowed list</span>)}
                    </div>
                  </li>
                );
              })}
            </ul>
          </Card>

          <Card title="Waiting for a second person" sub="A change applies only when its value has a recorded passing evaluation and an owner who didn't ask approves it. Requests expire after 7 days.">
            {!requests ? <Banner tone="error">The waiting requests couldn&apos;t be read. <button type="button" className="zs-link" onClick={state.reload}>Try again</button></Banner>
              : <RequestList rows={rows} approver={d.owner} busy={cancelling} describe={(r) => `${settingLabel(r.key)}: ${shown(r.previous)} to ${r.value}`} empty="Nothing is waiting."
              onDecide={(r, approve) => setDialog({ kind: "decide", r, approve })} onCancel={cancel} />}
          </Card>

          {d.owner && (
            <Card title="Allowed list" sub="Only a Zella Voice owner adds a value. Adding one changes nothing that runs: it still needs a passing evaluation and an approval.">
              <form className="sp-inline-form" onSubmit={(e) => { e.preventDefault(); if (add.value.trim()) setDialog({ kind: "add", ...add, value: add.value.trim() }); }}>
                <Field label="Setting">
                  <select value={add.key} onChange={(e) => setAdd({ ...add, key: e.target.value })}>
                    {d.settings.map((s) => <option key={s.key} value={s.key}>{settingLabel(s.key)}</option>)}
                  </select>
                </Field>
                <Field label="Value, exactly as the provider writes it"><input value={add.value} maxLength={80} onChange={(e) => setAdd({ ...add, value: e.target.value })} /></Field>
                <button type="submit" className="owner-secondary-button" disabled={!add.value.trim()}>Add to the list</button>
              </form>
            </Card>
          )}

          {dialog?.kind === "request" && (
            <GuardDialog title={`Ask to change ${settingLabel(dialog.key)}`} confirmLabel="Ask for approval" onClose={() => setDialog(null)}
              onConfirm={async ({ reason }) => {
                await callOwnerFunction("ai_model_request", { key: dialog.key, value: dialog.value, reason });
                setChoice({ ...choice, [dialog.key]: "" });
                done("Asked. It applies only after a passing evaluation and an owner's approval. Nothing has changed yet.");
              }}>
              <p>New value: {dialog.value}. It needs a recorded passing evaluation and a Zella Voice owner who didn&apos;t ask.</p>
            </GuardDialog>
          )}
          {dialog?.kind === "decide" && (
            <GuardDialog title={dialog.approve ? "Approve this model change" : "Reject this model change"} tone={dialog.approve ? "" : "danger"}
              reasonRequired={!dialog.approve} reasonLabel={dialog.approve ? "Note (kept in the audit log)" : "Why not (kept in the audit log)"}
              confirmLabel={dialog.approve ? "Approve and apply" : "Reject"} onClose={() => setDialog(null)}
              onConfirm={async ({ reason }) => {
                const r = await callOwnerFunction("ai_model_decide", { id: dialog.r.id, approve: dialog.approve, reason });
                done(aiDecideOutcome(r));
                if (r?.status === "applied") onChanged?.();
              }}>
              <p>{settingLabel(dialog.r.key)}: {shown(dialog.r.previous)} to {dialog.r.value}.</p>
              {dialog.approve && <p>This reaches every business at once.</p>}
            </GuardDialog>
          )}
          {dialog?.kind === "add" && (
            <GuardDialog title={`Add ${dialog.value} to the allowed list`} confirmLabel="Add to the list" onClose={() => setDialog(null)}
              onConfirm={async ({ reason }) => {
                await callOwnerFunction("ai_model_choice_add", { key: dialog.key, value: dialog.value, reason });
                setAdd({ ...add, value: "" });
                done(`Added to the allowed list for ${settingLabel(dialog.key)}. Nothing that runs has changed.`);
              }}>
              <p>For {settingLabel(dialog.key)}. Enter it exactly as the provider writes it.</p>
            </GuardDialog>
          )}
        </>
      );
    }}</LoadState>
  );
}
