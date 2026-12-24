// Numbers (design 2.5, 3.2; owner decisions AP3, AP4, AA6, AA8, AA14, AA15): every number with one main status in
// words, found by search and paged on the server (SCL-1), with the chosen number in a side panel (full screen on a
// phone). Reads zella_admin_numbers and zella_admin_voice_overview (counts), provider_overview (orders) and
// number_moves_list. Pausing, releasing, linking, moves and setup test calls are asked of the server, which decides.
import { useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { EmptyValue, can, rpc, since } from "../adminOps.jsx";
import ProviderOrders, { OrderDialog } from "../ProviderOrders";
import BusinessPicker from "../../settings/panels/BusinessPicker";
import { formatPhone } from "../voiceView.js";
import { moveCanCancel, moveCompleteWords, moveDialogWords, numberChips, numberPanelActions, numberStatus } from "../aiPhone.js";
import { useRead, useRegister } from "./useRead";
import { Chips, NotBuilt, ReadState, Skel, St } from "./parts";
import { GuardConfirm } from "../../ui/ConfirmPopup";
import { Popup } from "../../ui/Popup";
import { Alert, BeforeAfter, Box, Field, IconRow, IconRows, Mini, Minis, Tag, Timeline, TimelineItem, What } from "../../ui/PopupParts";
import { isDirty, tagTone } from "../../ui/popupLogic.js";
import { viewerZone } from "../../lib/time";
import { K } from "./kit.js";

const PAGE = 25;
const newKey = () => (globalThis.crypto?.randomUUID ? crypto.randomUUID() : `${Date.now().toString(16).padStart(8, "0").slice(-8)}-0000-4000-8000-${Math.random().toString(16).slice(2, 14).padEnd(12, "0")}`);
const fmtDay = (v) => (v ? new Date(v).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }) : "Never");

export default function NumbersView({ ctx }) {
  const { me } = ctx;
  const manage = can(me, "telephony.manage");
  const [chip, setChip] = useState("all");
  const [q, setQ] = useState(ctx.intent?.q ?? "");
  const [offset, setOffset] = useState(0);
  const [picked, setPicked] = useState(ctx.itemId ?? null);
  const [dialog, setDialog] = useState(() => {
    // /ai-phone/numbers?assign=<business id>: opened from a business page's "Assign a number"
    const b = new URLSearchParams(window.location.search).get("assign");
    return b && /^[0-9a-f-]{36}$/i.test(b) ? { kind: "assign", row: { business_id: b, e164: "" } } : null;
  });
  const [orderDialog, setOrderDialog] = useState(null);
  const overview = useRead(() => rpc("zella_admin_voice_overview", { p_from: since(1), p_to: null }), []);
  const orders = useRead(() => callOwnerFunction("provider_overview"), []);
  const status = chip === "active" || chip === "paused" ? chip : null;
  const list = useRead(() => rpc("zella_admin_numbers", { p_q: q.trim() || null, p_status: status, p_business: null, p_limit: PAGE, p_offset: offset }), [q.trim(), status, offset]);
  useRegister(ctx.register, overview.reload);
  useRegister(ctx.register, list.reload);
  useRegister(ctx.register, orders.reload);
  const o = overview.data;
  const openOrders = (orders.data?.orders ?? []).filter((x) => x.status === "requested" || x.status === "approved" || x.status === "placing" || x.status === "needs_check").length;
  const rows = list.data?.rows ?? [];
  const row = rows.find((r) => r.id === picked) ?? null;
  const done = (text) => { ctx.say(text); list.reload(); overview.reload(); };

  return (
    <>
      <div className={K.vhead}>
        <div><h2 tabIndex={-1}>Numbers</h2>
          <p>{o ? `${(o.numbers_active + o.numbers_paused).toLocaleString("en-US")} numbers, ${o.numbers_active.toLocaleString("en-US")} active. ${o.numbers_without_vapi ? `${o.numbers_without_vapi.toLocaleString("en-US")} active ${o.numbers_without_vapi === 1 ? "number isn't" : "numbers aren't"} linked to voice.` : "Every active number is linked to voice."}` : "Every number, its health and its orders."}</p></div>
        {manage && <span className={K.acts}><button type="button" className={K.ghost} onClick={() => setDialog({ kind: "assign", row: { business_id: "", e164: "" } })}>Assign a number</button>
          <button type="button" className={K.btn} onClick={() => setOrderDialog({ kind: "purchase", key: newKey() })}>Ask to buy a number</button></span>}
      </div>
      <Chips label="Show numbers" items={numberChips(o, orders.data ? openOrders : null)} value={chip} onChange={(k) => { setChip(k); setOffset(0); setPicked(null); }} />
      <NotBuilt title="Texting registration is per business, covering every number it has.">Its status isn&apos;t on this server yet, so it isn&apos;t shown here. Texts stay off for a business until it is approved.</NotBuilt>
      {chip === "orders" ? <OrdersAndMoves ctx={ctx} /> : (
        <div className={K.ld}>
          <div className={K.lcol}>
            <label className={K.inp}><span className={K.sr}>Search numbers</span>
              <input type="search" value={q} onChange={(e) => { setQ(e.target.value); setOffset(0); }} placeholder="Number, business or label" maxLength={60} /></label>
            <ReadState r={list} what="numbers" skeleton={<>{[0, 1, 2, 3, 4].map((i) => <Skel key={i} h={64} label="Loading a number" />)}</>}>
              {(d) => d.rows.length ? (
                <>
                  <div className={K.lfoot}><span>{d.total.toLocaleString("en-US")} {d.total === 1 ? "number matches" : "numbers match"}</span></div>
                  <div role="list">
                    {d.rows.map((r) => {
                      const s = numberStatus(r);
                      return (
                        <div key={r.id} role="listitem"><button type="button" className={K.lrow} aria-current={r.id === picked ? "true" : undefined} onClick={() => setPicked(r.id)}>
                          <St tone={s.tone}>{s.word}</St>
                          <span className="r">{r.calls_30d} calls, 30 days</span>
                          <b>{formatPhone(r.e164)}</b>
                          <small>{r.business_name}. {s.sentence}</small>
                        </button></div>
                      );
                    })}
                  </div>
                  <Pages total={d.total} offset={offset} onChange={setOffset} />
                </>
              ) : q.trim() || status ? (
                <div className={K.nb} data-state="empty"><b>No numbers match.</b><span className={K.muted}>Try another search, or show all numbers.</span>
                  <button type="button" className={K.link} onClick={() => { setQ(""); setChip("all"); }}>Clear the search</button></div>
              ) : (
                <div className={K.nb} data-state="empty"><b>No numbers yet.</b><span className={K.muted}>Numbers bought or assigned to a business show here. Until then no calls can reach Zella Voice.</span></div>
              )}
            </ReadState>
          </div>
          {row && <NumberPanel row={row} ctx={ctx} manage={manage} onBack={() => setPicked(null)} onAction={setDialog} />}
        </div>
      )}
      {dialog && <NumberDialog dialog={dialog} onClose={() => setDialog(null)} done={done} />}
      {orderDialog && <OrderDialog dialog={orderDialog} onClose={() => setOrderDialog(null)} onDone={(t) => { ctx.say(t); orders.reload(); ctx.refreshToday(); }} />}
    </>
  );
}

function Pages({ total, offset, onChange }) {
  const page = Math.floor(offset / PAGE) + 1, pages = Math.max(1, Math.ceil(total / PAGE));
  return (
    <div className={K.lfoot}>
      <span>Showing {total ? offset + 1 : 0} to {Math.min(offset + PAGE, total)} of {total.toLocaleString("en-US")}</span>
      <span className={K.acts}>
        <button type="button" className={K.link} disabled={page <= 1} onClick={() => onChange(offset - PAGE)}>Previous</button>
        <span>Page {page} of {pages}</span>
        <button type="button" className={K.link} disabled={page >= pages} onClick={() => onChange(offset + PAGE)}>Next</button>
      </span>
    </div>
  );
}

// The chosen number in a side panel (the pop-up system, owner decision MA3): its calls in mini cards, where it reaches
// in icon rows, and its actions in the footer. Back, Close and Escape go back to the list.
function NumberPanel({ row, ctx, manage, onBack, onAction }) {
  const s = numberStatus(row);
  const setup = row.business_state === "setup";
  const tests = useRead(() => (setup ? callOwnerFunction("setup_test_calls", { businessId: row.business_id }) : Promise.resolve({})), [row.business_id, setup]);
  // on only when the server says so now; a failed or old read is never shown as "off" (UX-1)
  const testOn = tests.status === "ok" && tests.data?.switch_on === true;
  const actions = numberPanelActions(row, { manage });
  const blocked = actions.find((a) => a.disabled);
  const reaches = row.agent ? `${row.agent.name ?? "Receptionist"}, ${row.agent.status === "active" ? "on" : "off"}` : "No receptionist";
  return (
    <Popup size="narrow" tint="core" icon="call" title={formatPhone(row.e164)} onClose={onBack}
      eyebrow={<span>AI and phone, Numbers</span>}
      sub={<><Tag tone={tagTone(s.tone)}>{s.word}</Tag><span>{row.business_name}</span></>}
      footer={<>
        {actions.filter((a) => a.key === "pause" || a.key === "resume").map((a) => (
          <button key={a.key} type="button" className={a.key === "pause" ? "zp-btn quiet" : "zp-btn ghost"} onClick={() => onAction({ kind: a.key, row })}>{a.label}</button>
        ))}
        <span className="zp-sp" />
        {ctx.onOpenBusiness ? <button type="button" className="zp-btn" onClick={() => ctx.onOpenBusiness(row.business_id)}>Open business</button>
          : <button type="button" className="zp-btn ghost" onClick={onBack}>Back to numbers</button>}
      </>}>
      <p className="zp-muted">{s.sentence}</p>
      <Minis>
        <Mini tint="core" label="Calls, 30 days" value={(row.calls_30d ?? 0).toLocaleString("en-US")} />
        <Mini label="Last call" value={row.last_call_at ? new Date(row.last_call_at).toLocaleTimeString("en-US", { timeZone: viewerZone(), hour: "numeric", minute: "2-digit" }) : <EmptyValue label="Never" />} note={row.last_call_at ? new Date(row.last_call_at).toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric" }) : "No calls yet"} />
        <Mini tint="cust" label="Reaches" value={row.agent ? (row.agent.status === "active" ? "On" : "Off") : "No one"} note={row.agent ? "Receptionist" : "No receptionist"} />
      </Minis>
      {s.word === "Not linked to voice" && manage && <div><button type="button" className="zp-btn" onClick={() => onAction({ kind: "link", row })}>Link to voice</button></div>}
      <IconRows>
        <IconRow icon="support_agent" label="Reaches" value={reaches} right={row.agent ? <Tag tone={row.agent.status === "active" ? "on" : ""}>{row.agent.status === "active" ? "On" : "Off"}</Tag> : <Tag tone="w">Missing</Tag>} />
        <IconRow icon="verified_user" label="Carrier status" value="Carrier checks aren't built" right={<Tag>Not available yet</Tag>} />
        <IconRow icon="sell" label="Label" value={row.label || <EmptyValue label="No label" />} />
      </IconRows>
      <Box title="History">
        <Timeline label="History">
          {row.last_call_at && <TimelineItem state="now" icon="call" title="Last call" note={fmtDay(row.last_call_at)} />}
          <TimelineItem state="done" title="Added" note={fmtDay(row.created_at)} tag={<Tag tone="ok">Done</Tag>} />
        </Timeline>
      </Box>
      <Alert tone="n" title="Spam reports and monthly cost per number">A manual spam flag and the number&apos;s monthly cost have no server read yet. <Tag>Not built yet</Tag></Alert>
      {setup && (
        <div className="zp-acts">
          <button type="button" className="zp-btn ghost" aria-disabled={!testOn} disabled={!testOn} onClick={() => onAction({ kind: "test", row })}>Place a setup test call</button>
          {!testOn && (tests.status === "loading" ? <span className="zp-muted">Checking the switch…</span>
            : tests.status === "ok" && tests.data?.switch_on === false ? <span className="zp-muted">Setup test calls is off. The two Zella Voice owners switch it on.</span>
            : <><span className="zp-muted">Couldn&apos;t check the setup test calls switch. Nothing was changed.</span><button type="button" className="zp-btn ghost sm" onClick={tests.reload}>Try again</button></>)}
        </div>
      )}
      {actions.some((a) => a.key === "move" || a.key === "release") && (
        <div className="zp-acts">
          {actions.filter((a) => a.key === "move" || a.key === "release").map((a) => (
            <button key={a.key} type="button" className={a.key === "release" ? "zp-btn quiet sm" : "zp-btn ghost sm"} disabled={Boolean(a.disabled)} title={a.disabled || undefined}
              onClick={() => onAction({ kind: a.key, row })}>{a.label}</button>
          ))}
        </div>
      )}
      {blocked && <p className="zp-muted">{blocked.disabled}</p>}
      {!manage && <p className="zp-muted">Your admin role can see numbers. Pausing, moves and releasing need a role that manages phone numbers.</p>}
    </Popup>
  );
}

function NumberDialog({ dialog, onClose, done }) {
  const { row } = dialog;
  const phone = formatPhone(row.e164);
  const [to, setTo] = useState("");
  const [consent, setConsent] = useState({ note: "", at: "" });
  const [vapi, setVapi] = useState("");
  const [assignStart] = useState(() => ({ e164: "", businessId: row.business_id ?? "", vapi: "", label: "" }));
  const [assign, setAssign] = useState(assignStart);
  if (dialog.kind === "pause" || dialog.kind === "resume") {
    const pause = dialog.kind === "pause";
    return (
      <GuardConfirm tone={pause ? "danger" : ""} tint="core" icon={pause ? "pause_circle" : "play_circle"} title={pause ? `Pause ${phone}` : `Resume ${phone}`} confirmLabel={pause ? "Pause" : "Resume"} onClose={onClose}
        eyebrow={<span>{row.business_name}</span>}
        what={pause ? [["call", `Callers to ${row.business_name} on this number go to its fallback number, else hear a short "can't take calls right now" message`], ["sim_card", "The number stays with the carrier"]]
          : [["receipt_long", "The business's plan must include another number"]]}
        onConfirm={async ({ reason }) => {
          await callOwnerFunction("number_set_status", { id: row.id, status: pause ? "paused" : "active", reason });
          done(pause ? `${phone} is paused.` : `${phone} is active again.`);
        }}>
        <BeforeAfter label="Number" now={pause ? "Active" : "Paused"} after={pause ? "Paused" : "Active"} danger={pause} />
      </GuardConfirm>
    );
  }
  if (dialog.kind === "release") {
    return (
      <GuardConfirm tone="danger" icon="delete" word="RELEASE" title={`Release ${phone} from Zella Voice`} confirmLabel="Release" onClose={onClose}
        eyebrow={<span className="zp-tag d">Can&apos;t be undone here</span>}
        onConfirm={async ({ reason }) => { await rpc("zella_admin_number_release", { p_id: row.id, p_reason: reason }); done(`${phone} was released from Zella Voice.`); }}>
        <BeforeAfter label="Number" now={row.status === "paused" ? "Paused" : "Active"} nowNote={row.business_name} after="Released" afterNote="No longer answers" danger />
        <What danger items={[["history", "Its past calls are kept"], ["payments", "It isn't canceled at the carrier, so it keeps costing money until a release order is approved"]]} />
      </GuardConfirm>
    );
  }
  if (dialog.kind === "link") {
    return (
      <GuardConfirm tint="core" icon="link" title={`Link ${phone} to voice`} confirmLabel="Link" onClose={onClose} dirty={isDirty({ vapi: "" }, { vapi })} eyebrow={<span>{row.business_name}</span>}
        onConfirm={async ({ reason }) => {
          if (!vapi.trim()) throw new Error("Enter the number's reference from Vapi, the voice provider.");
          await callOwnerFunction("number_assign", { id: row.id, businessId: row.business_id, e164: row.e164, vapiPhoneNumberId: vapi.trim(), label: row.label ?? "", reason });
          done(`${phone} is linked to voice.`);
        }}>
        <Field label="Number reference from Vapi, the voice provider" icon="link"><input value={vapi} onChange={(e) => setVapi(e.target.value)} maxLength={100} /></Field>
      </GuardConfirm>
    );
  }
  if (dialog.kind === "assign") {
    return (
      <GuardConfirm tint="core" icon="add_call" title="Assign a number to a business" confirmLabel="Assign" onClose={onClose} dirty={isDirty(assignStart, assign)}
        what={[["sim_card", "A number Zella Voice already has with the carrier"], ["storefront", "Each business and location has its own number"]]}
        onConfirm={async ({ reason }) => {
          const e164 = assign.e164.replace(/[\s()-]/g, "");
          if (!/^\+[1-9]\d{7,14}$/.test(e164)) throw new Error("Enter the number with its country code, like +15555550100.");
          if (!assign.businessId) throw new Error("Choose a business.");
          await callOwnerFunction("number_assign", { e164, businessId: assign.businessId, vapiPhoneNumberId: assign.vapi.trim() || null, label: assign.label.trim(), reason });
          done(`${formatPhone(e164)} is assigned.`);
        }}>
        <Field label="Number, with its country code" icon="call"><input value={assign.e164} onChange={(e) => setAssign({ ...assign, e164: e.target.value })} placeholder="+15555550100" /></Field>
        <BusinessPicker value={assign.businessId} onChange={(v) => setAssign({ ...assign, businessId: v })} onlyAvailable />
        <Field label="Number reference from Vapi, the voice provider (optional)" icon="link"><input value={assign.vapi} onChange={(e) => setAssign({ ...assign, vapi: e.target.value })} maxLength={100} /></Field>
        <Field label="Label (optional)" icon="sell"><input value={assign.label} onChange={(e) => setAssign({ ...assign, label: e.target.value })} maxLength={60} placeholder="Front desk" /></Field>
      </GuardConfirm>
    );
  }
  if (dialog.kind === "test") {
    return (
      <GuardConfirm tint="core" icon="call" title={`Place a setup test call to ${row.business_name}`} confirmLabel="Ask for the test call" onClose={onClose}
        what={[["call", "Only the business's own number during setup"], ["event_repeat", "At most 5 a day"], ["receipt_long", "Every test call is logged"]]}
        onConfirm={async ({ reason }) => {
          const r = await callOwnerFunction("setup_test_call_request", { businessId: row.business_id, numberId: row.id, reason });
          done(r?.mode === "dry_run" ? "Recorded as a dry run. No call was placed because the switch is off." : `Recorded. The test call to the number ending ${String(r?.to ?? "").replace(/\D/g, "")} is logged.`);
        }}>
      </GuardConfirm>
    );
  }
  return (
    <GuardConfirm tint="core" icon="swap_horiz" title={`Prepare a move for ${phone}`} confirmLabel="Prepare the move" onClose={onClose} size="dialog560" dirty={isDirty({ to: "", note: "", at: "" }, { to, ...consent })}
      what={[["storefront", `From ${row.business_name}`], ["how_to_reg", "Either Zella Voice owner approves, after the business's consent"], ["schedule", "Then a 24 hour hold before it can be completed"]]}
      onConfirm={async ({ reason }) => {
        if (!to) throw new Error("Choose the business it moves to.");
        await callOwnerFunction("number_move_prepare", { numberId: row.id, toBusinessId: to, consentNote: consent.note, consentAt: consent.at ? new Date(consent.at).toISOString() : null, reason });
        done("Prepared. Either Zella Voice owner approves it, then it waits for a 24 hour hold. Nothing has moved yet.");
      }}>
      <BusinessPicker value={to} onChange={setTo} label="Business it moves to" />
      <Field label="Consent: who agreed and how" icon="how_to_reg"><input value={consent.note} onChange={(e) => setConsent({ ...consent, note: e.target.value })} maxLength={300} placeholder="Owner agreed by email" /></Field>
      <Field label="When they agreed" icon="event"><input type="datetime-local" value={consent.at} onChange={(e) => setConsent({ ...consent, at: e.target.value })} /></Field>
    </GuardConfirm>
  );
}

const MOVE_WORD = { prepared: ["Waiting for approval", "amb"], approved: ["Approved, in the 24 hour hold", "grey"], completed: ["Done", "ok"], rejected: ["Rejected", "grey"], cancelled: ["Canceled", "grey"] };

function OrdersAndMoves({ ctx }) {
  const moves = useRead(() => callOwnerFunction("number_moves_list", { limit: 50 }), []);
  useRegister(ctx.register, moves.reload);
  const [dialog, setDialog] = useState(null);
  const moveWords = moveDialogWords(dialog);
  const done = (t) => { ctx.say(t); moves.reload(); ctx.refreshToday(); };
  const who = { approver: Boolean(ctx.viewer), email: ctx.me?.email ?? "" };
  return (
    <>
      <ProviderOrders me={ctx.me} say={(t) => { ctx.say(t); ctx.refreshToday(); }} errors={false} />
      <div className={K.card}>
        <h3>Number moves</h3>
        <p className={K.muted}>Any admin prepares a move with the business&apos;s consent. Either Zella Voice owner approves, then it waits 24 hours before it can be completed.</p>
        <ReadState r={moves} what="number moves">
          {(rows) => (Array.isArray(rows) && rows.length ? (
            <div className={K.tablewrap}>
              <table className={K.table}>
                <thead><tr><th>Number</th><th>From</th><th>To</th><th>Status</th><th>Prepared by</th><th aria-label="Actions" /></tr></thead>
                <tbody>{rows.map((m) => (
                  <tr key={m.id}>
                    <td>Ending {String(m.number).replace(/\D/g, "")}</td><td>{m.from_business_name}</td><td>{m.to_business_name}</td>
                    <td><St tone={MOVE_WORD[m.status]?.[1] ?? "grey"}>{MOVE_WORD[m.status]?.[0] ?? "Unknown"}</St></td>
                    <td>{m.prepared_by_email ?? "A former admin"}</td>
                    <td className={K.acts}>
                      {m.can_decide && <><button type="button" className={K.ghost} onClick={() => setDialog({ m, approve: false })}>Decline</button><button type="button" className={K.btn} onClick={() => setDialog({ m, approve: true })}>Approve</button></>}
                      {m.can_complete && <button type="button" className={K.btn} onClick={() => setDialog({ m, complete: true })}>Complete the move</button>}
                      {moveCanCancel(m, who) && <button type="button" className={K.ghost} onClick={() => setDialog({ m, cancel: true })}>Cancel the move</button>}
                    </td>
                  </tr>))}</tbody>
              </table>
            </div>
          ) : <p className={K.muted} data-state="empty">No number moves yet.</p>)}
        </ReadState>
      </div>
      {dialog && (
        <GuardConfirm tint="core" icon="swap_horiz" title={moveWords.title} tone={moveWords.danger ? "danger" : ""}
          reasonRequired={moveWords.reason} confirmLabel={moveWords.confirmLabel} cancelLabel={moveWords.cancelLabel} onClose={() => setDialog(null)}
          onConfirm={async ({ reason }) => {
            if (dialog.cancel) { await callOwnerFunction("number_move_cancel", { id: dialog.m.id, reason }); done("Move canceled. The number stays where it is."); return; }
            if (dialog.complete) { done(moveCompleteWords(await callOwnerFunction("number_move_complete", { id: dialog.m.id }))); return; }
            const r = await callOwnerFunction("number_move_decide", { id: dialog.m.id, approve: dialog.approve, reason });
            done(dialog.approve ? `Approved. It can be completed after ${fmtDay(r?.hold_until)}.` : "Declined. Nothing moved.");
          }}>
          <BeforeAfter label={`Number ending ${String(dialog.m.number).replace(/\D/g, "")}`} now={dialog.m.from_business_name} after={dialog.m.to_business_name} danger={dialog.approve === false} />
          <IconRows><IconRow icon="how_to_reg" label="Consent" value={dialog.m.consent_note || "Not recorded"} /></IconRows>
        </GuardConfirm>
      )}
    </>
  );
}
