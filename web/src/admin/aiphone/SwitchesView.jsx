// Switches (design 3.7; owner decisions AA2, AA12, AA13): every live switch with its state in words, the requests
// waiting with their two approval slots, asks to stop, message only for one business, and the scheduled jobs calls
// depend on. Reads zella_live_switches and zella_admin_scheduler_health. Only the owner or the partner turns a switch
// off (OFF typed and a reason); other admins ask to stop, which stops nothing by itself. Turning on needs both of
// them. The database decides each one (sql/zella_platform_approvers.sql).
import { useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { EmptyValue, rpc } from "../adminOps.jsx";
import BusinessPicker from "../../settings/panels/BusinessPicker";
import { allJobs, jobLabel, jobState } from "../jobState.js";
import { askStopWords, cancelFailWords, switchDecideWords, switchGroups, switchLists, switchName, switchSummary } from "../aiPhone.js";
import { offNotice } from "../../copy/liveSwitches";
import { clock, useRead, useRegister } from "./useRead";
import { ReadState, Skel, St } from "./parts";
import { GuardConfirm } from "../../ui/ConfirmPopup";
import { Alert, ApprovalSlot, Approvals, BeforeAfter, IconRow, IconRows, Tag } from "../../ui/PopupParts";
import { viewerZone } from "../../lib/time";
import { K } from "./kit.js";

const CALL_JOBS = /every5|every15|hourly|emergency|number_orders|call_samples|ai_rollouts/;

export default function SwitchesView({ ctx }) {
  const r = useRead(() => callOwnerFunction("live_switches"), []);
  const jobs = useRead(() => rpc("zella_admin_scheduler_health"), []);
  useRegister(ctx.register, r.reload);
  useRegister(ctx.register, jobs.reload);
  const [dialog, setDialog] = useState(null);
  const [business, setBusiness] = useState("");
  const [canceling, setCanceling] = useState(null);   // one cancel at a time; every Cancel button waits meanwhile
  const cancel = async (q) => {
    if (canceling) return;
    setCanceling(q.id);
    try { await callOwnerFunction("live_switch_cancel", { id: q.id }); done("Request canceled. Nothing was changed."); }
    catch (e) { ctx.say(cancelFailWords(e), "error"); }
    finally { setCanceling(null); }
  };
  const firstStop = useRef(null);
  const stopAsked = ctx.intent?.stop ? ctx.intent.at : 0;
  useEffect(() => { if (stopAsked && r.data) firstStop.current?.focus(); }, [stopAsked, r.data]);
  const done = (text) => { ctx.say(text); r.reload(); ctx.refreshToday(); };
  const d = r.data;
  const approverWords = d?.approver ? "Either Zella Voice owner turns a switch off, with OFF typed and a reason. Turning one on needs the two owners: one asks, the other approves. Always one business first."
    : "Either Zella Voice owner turns a switch off. You can ask them to stop something: it sends a request to both owners and stops nothing by itself. Turning one on needs the two owners.";

  return (
    <>
      <div className={K.vhead}><div><h2 tabIndex={-1}>Switches</h2><p>{approverWords}</p></div></div>
      <ReadState r={r} what="the switches" skeleton={<><Skel h={48} /><Skel h={420} label="Loading the switches" /></>}>
        {() => {
          const sum = switchSummary(d);
          if (!sum) {
            return (
              <div className={K.err} role="alert" data-state="error">
                <p><b>Couldn&apos;t read the switches.</b> The server&apos;s answer had no switch list, so no count is shown. Nothing was changed.</p>
                <button type="button" className={K.ghost} onClick={r.reload}>Try again</button>
              </div>
            );
          }
          const groups = switchGroups(d);
          const { asks, messageOnly, requests } = switchLists(d);
          const waiting = (requests ?? []).filter((q) => q.status === "requested");
          const unavailable = (what) => (
            <div className={K.err} role="alert" data-state="error">
              <p><b>Couldn&apos;t read {what}.</b> The server&apos;s answer didn&apos;t include them, so nothing is shown in their place.</p>
              <button type="button" className={K.ghost} onClick={r.reload}>Try again</button>
            </div>
          );
          let marked = false;
          return (
            <>
              <div className={K.done}><span><b>{sum.listed} switches:</b> {sum.on} on, {sum.off} off. {sum.waiting == null ? "Requests waiting aren't available." : `${sum.waiting} ${sum.waiting === 1 ? "request" : "requests"} waiting.`}</span></div>
              {!d.partner_set && <p className={K.note}><b>Only one Zella Voice owner is named yet.</b> Switching on needs two Zella Voice owners, so nothing can be switched on until another one is named.</p>}
              {waiting.map((q) => <Request key={q.id} q={q} me={d.approver_kind} busy={canceling} onDecide={(approve) => setDialog({ kind: "decide", q, approve, me: d.approver_kind })} onCancel={() => cancel(q)} />)}
              {!asks && unavailable("the asks to stop")}
              {(asks ?? []).map((s) => (
                <div key={s.id} className={K.wait} data-stop-ask>
                  <div>
                    <div className={K.eyebrow}>Asked to stop</div>
                    <h3>{switchName(s.key)}{s.business_name ? ` for ${s.business_name}` : ""}</h3>
                    <p className={K.muted}>Asked by {s.asked_by_email ?? "a former admin"}, {new Date(s.created_at).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" })}: {s.reason}</p>
                  </div>
                  {s.can_dismiss && <div className={K.acts}>
                    <button type="button" className={K.ghost} onClick={() => setDialog({ kind: "dismiss", s })}>Dismiss</button>
                    <button type="button" className={K.btn} onClick={() => setDialog({ kind: "off", key: s.key, businessId: s.business_id, name: s.business_name })}>Turn off</button>
                  </div>}
                </div>
              ))}
              {groups.map((g) => (
                <div key={g.title} className={K.card}>
                  <h3>{g.title}</h3>
                  <div role="list">
                    {g.rows.map((s) => {
                      const isFirst = !marked && s.action && (s.action.kind === "off" || s.action.kind === "ask_stop");
                      if (isFirst) marked = true;
                      return (
                        <div key={s.key} className={K.srow} role="listitem" data-switch={s.key}>
                          <span><b>{s.name}</b>{s.help && <small>{s.help}</small>}</span>
                          <St tone={s.tone}>{s.word}</St>
                          <span className={K.muted}>{s.since}</span>
                          <span className={K.acts}>
                            {s.tag && <span className={s.tag === "Request waiting" ? K.tagW : K.tag}>{s.tag}</span>}
                            {s.action && <button type="button" ref={isFirst ? firstStop : undefined} className={K.ghost}
                              onClick={() => setDialog({ kind: s.action.kind, key: s.key })}>{s.action.label}</button>}
                          </span>
                        </div>
                      );
                    })}
                  </div>
                </div>
              ))}
              {d.approver === false && <p className={K.muted}>Ask to stop sends a request to the two Zella Voice owners. Stops nothing by itself.</p>}
              <div className={K.card}>
                <h3>One business</h3>
                <p className={K.muted}>Put one business on message only: its receptionist takes messages and books nothing. Returning it to full service needs the two Zella Voice owners.</p>
                {!messageOnly && unavailable("which businesses are on message only")}
                {(messageOnly ?? []).map((m) => (
                  <div key={m.business_id} className={K.srow}>
                    <span><b>{m.business_name}</b><small>Since {new Date(m.since).toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric" })}, by {m.set_by_email ?? "a former admin"}: {m.reason}</small></span>
                    <St tone="amb">Message only</St><span />
                    <span>{d.can_request && <button type="button" className={K.ghost} onClick={() => setDialog({ kind: "request", businessId: m.business_id, name: m.business_name })}>Ask to return to full service</button>}</span>
                  </div>
                ))}
                {(d.can_turn_off || d.can_ask_stop) && (
                  <div className={K.frow}>
                    <div className={K.inp}><BusinessPicker value={business} onChange={setBusiness} /></div>
                    <span /><span />
                    <button type="button" className={K.ghost} disabled={!business} onClick={() => setDialog({ kind: d.can_turn_off ? "off" : "ask_stop", businessId: business })}>
                      {d.can_turn_off ? "Put on message only" : "Ask for message only"}</button>
                  </div>
                )}
              </div>
            </>
          );
        }}
      </ReadState>
      <div className={K.card}>
        <h3>Scheduled jobs</h3>
        <ReadState r={jobs} what="the scheduled jobs">
          {(h) => {
            const rows = allJobs(h).filter((j) => CALL_JOBS.test(j.name));
            return rows.length ? (
              <div className={K.tablewrap}>
                <table className={K.table}>
                  <thead><tr><th>Job</th><th>Runs</th><th>Status</th><th>Last ran</th></tr></thead>
                  <tbody>{rows.map((j) => { const st = jobState(h, j.name); return (
                    <tr key={j.name}><td>{jobLabel(j.name)}</td><td>{j.schedule ?? <EmptyValue />}</td><td><St tone={st.on ? "ok" : "grey"}>{st.label}</St></td>
                      <td>{j.last_run?.at ? clock(j.last_run.at) : "Never"}</td></tr>); })}</tbody>
                </table>
              </div>
            ) : <p className={K.muted} data-state="empty">No call jobs are created on this database yet.</p>;
          }}
        </ReadState>
      </div>
      {dialog && <SwitchDialog dialog={dialog} onClose={() => setDialog(null)} done={done} onAsked={() => setBusiness("")} />}
    </>
  );
}

function Request({ q, me, busy, onDecide, onCancel }) {
  const owner = (q.approvals ?? []).find((a) => a.as === "owner");
  const partner = (q.approvals ?? []).find((a) => a.as === "partner");
  const slot = (who, a) => a ? <span className="y">{who === "owner" ? "A Zella Voice owner" : "Another Zella Voice owner"}, {a.email}, approved {new Date(a.at).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" })}</span>
    : <span>{who === "owner" ? "A Zella Voice owner" : "Another Zella Voice owner"}, {q.waiting_for === "owner_and_partner" || q.waiting_for === who ? "waiting" : "not needed"}</span>;
  return (
    <div className={K.wait} data-request={q.id}>
      <div>
        <div className={K.eyebrow}>Request waiting</div>
        <h3>{q.key === "full_service" ? `Return ${q.business_name ?? "a removed business"} to full service` : `Switch on ${switchName(q.key)} ${q.business_name ? `for ${q.business_name} only` : "for every business"}`}</h3>
        <p className={K.muted}>Asked by {q.requested_by_email ?? "a former admin"}: {q.reason}. {q.mine ? "You asked for this, so the other Zella Voice owner approves." : me ? "" : "Only the two Zella Voice owners approve."}</p>
        <div className={K.slots}>{slot("owner", owner)}{slot("partner", partner)}</div>
      </div>
      <div className={K.acts}>
        {q.can_decide && <><button type="button" className={K.ghost} onClick={() => onDecide(false)}>Decline</button><button type="button" className={K.btn} onClick={() => onDecide(true)}>Approve</button></>}
        {q.mine && <button type="button" className={K.ghost} onClick={onCancel} disabled={Boolean(busy)} aria-busy={busy === q.id}>{busy === q.id ? "Canceling…" : "Cancel request"}</button>}
      </div>
    </div>
  );
}

function SwitchDialog({ dialog, onClose, done, onAsked }) {
  const name = dialog.businessId ? (dialog.name ?? "this business") : switchName(dialog.key);
  if (dialog.kind === "off") {
    return (
      <GuardConfirm tone="danger" icon="power_settings_new" word="OFF" title={dialog.businessId ? `Put ${name} on message only` : `Turn off ${name}`}
        eyebrow={<span className="zp-tag d">Stops at once</span>}
        what={[dialog.businessId ? ["support_agent", "Its receptionist keeps answering and taking messages"] : ["block", `Stops ${name} at once for every business`],
          dialog.businessId ? ["event_busy", "It stops booking, changing appointments and contacting customers"] : null,
          ["group", "Turning it back on needs the two Zella Voice owners"]]}
        confirmLabel={dialog.businessId ? "Put on message only" : "Turn off now"} onClose={onClose}
        onConfirm={async ({ reason, word }) => {
          const r = await callOwnerFunction("live_switch_off", { key: dialog.key, businessId: dialog.businessId, confirm: word, reason });
          // a waiting request that the switch off cancelled is said, never "nothing changed" (review 6182355085)
          done(r?.changed === false ? offNotice(r, dialog.businessId, dialog.key)
            : (dialog.businessId ? `${name} is on message only now.` : `${name} is off now, for every business.`)
              + (Number(r?.requests_cancelled) > 0 ? (dialog.businessId ? " The waiting request to return it to full service was cancelled." : " The waiting request to turn it on was cancelled.") : ""));
        }}>
      </GuardConfirm>
    );
  }
  if (dialog.kind === "ask_stop") {
    return (
      <GuardConfirm tone="danger" icon="front_hand" title={dialog.businessId ? "Ask for message only" : `Ask to stop ${name}`} confirmLabel="Send the request" onClose={onClose}
        what={[["send", "Sends a request to the two Zella Voice owners"], ["pan_tool", "Stops nothing by itself: nothing stops until either owner turns it off"]]}
        onConfirm={async ({ reason }) => {
          const r = await callOwnerFunction("live_switch_ask_stop", { key: dialog.key, businessId: dialog.businessId, reason });
          done(askStopWords(r));
          if (dialog.businessId) onAsked();
        }}>
      </GuardConfirm>
    );
  }
  if (dialog.kind === "request") {
    return (
      <GuardConfirm tint="core" icon="toggle_on" title={dialog.businessId ? `Ask to return ${name} to full service` : `Ask to turn on ${name}`} confirmLabel="Ask for approval" onClose={onClose}
        what={[["checklist", "Say what was checked"], ["group", "Nothing changes until the two Zella Voice owners both approve"], ["person_off", "You can't approve your own request"]]}
        onConfirm={async ({ reason }) => {
          await callOwnerFunction("live_switch_request", { key: dialog.key, businessId: dialog.businessId, reason });
          done("Asked. Nothing changes until the two Zella Voice owners both approve.");
        }}>
      </GuardConfirm>
    );
  }
  if (dialog.kind === "dismiss") {
    return (
      <GuardConfirm tint="core" icon="do_not_disturb_on" title={`Dismiss the ask to stop ${switchName(dialog.s.key)}`} confirmLabel="Dismiss" onClose={onClose}
        what={[["chat", "Say why it can stay on"], ["visibility", "The admin who asked sees your reason in the audit log"]]}
        onConfirm={async ({ reason }) => { await callOwnerFunction("live_switch_stop_dismiss", { id: dialog.s.id, reason }); done("Dismissed. The switch stays as it was."); }}>
      </GuardConfirm>
    );
  }
  const q = dialog.q;
  // the two approval slots: solid once given, Your turn on the one waiting for the viewer
  const given = (as) => (q.approvals ?? []).find((x) => x.as === as);
  const slot = (as, label, alt) => {
    const a = given(as);
    const yours = !a && dialog.me === as;
    return <ApprovalSlot name={a?.email ?? (yours ? "You" : label)} alt={alt} state={a ? "done" : yours ? "yours" : "waiting"}
      note={a ? `${label}, ${new Date(a.at).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" })}` : yours ? `${label}, you` : label} />;
  };
  const count = (q.approvals ?? []).length;
  const scope = q.business_name ? `On, ${q.business_name} only` : "On, every business";
  return (
    <GuardConfirm size={dialog.approve ? "narrow" : "dialog"} tint="calm" icon={dialog.approve ? "bolt" : "block"}
      title={dialog.approve ? `Approve: switch on ${switchName(q.key)}` : "Decline this request"} tone={dialog.approve ? "" : "danger"} word={dialog.approve ? "ON" : ""} wordVerb="approve"
      eyebrow={<span>AI and phone, Switches</span>} sub={<Tag tone="w">{`${count} of 2 approvals`}</Tag>}
      reasonRequired={!dialog.approve} reasonLabel={dialog.approve ? "Note" : "Why not"}
      confirmLabel={dialog.approve ? "Approve" : "Decline"} onClose={onClose}
      onConfirm={async ({ reason, word }) => {
        const r = await callOwnerFunction("live_switch_decide", { id: q.id, approve: dialog.approve, confirm: word, reason });
        done(switchDecideWords(r, dialog.approve));
      }}>
      {dialog.approve && <Alert tone="n" title="Switching on needs the two Zella Voice owners">It switches on at once if the other owner has already said yes; otherwise your yes waits for theirs.</Alert>}
      <Approvals>{slot("owner", "A Zella Voice owner", false)}{slot("partner", "Another Zella Voice owner", true)}</Approvals>
      <BeforeAfter label={switchName(q.key)} now="Off" after={dialog.approve ? scope : "Stays off"} danger={!dialog.approve} />
      <IconRows><IconRow icon="person" label="Asked by" value={q.requested_by_email ?? "A former admin"} /><IconRow icon="chat" label="Why" value={q.reason} /></IconRows>
    </GuardConfirm>
  );
}
