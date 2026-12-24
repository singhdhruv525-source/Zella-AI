// Settings, Communication: the phone line, texting and email, the messages customers get, who opens recordings and where reviews are left.
import { useState } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { orThrow, useLoad } from "../../BusinessShared";
import { senderSummary } from "../../businessEmailSetup";
import { makeTerm } from "../../businessWorkspace";
import { humanize } from "../../copy/labels";
import { formatDate, formatPhoneUs } from "../../lib/format";
import { supabase } from "../../supabase";
import { templatesForBusiness } from "../../templatePrecedence.js";
import { registrationView } from "../../textingRegistration.js";
import { CALL_ACCESS_UNKNOWN, callAccessState } from "../callAccess.js";
import { Act, Box, Flip, H, Item, Links, Loaded, MUTED, NOTE, Problem, Rows, Status, Two, WIDE, WriteButton } from "./parts";
import { ask, read } from "./settingsApi";
import { MAIN_TEMPLATES, sampleOf, smsParts, templateRows } from "./settingsModel";

const TINT_OF = { success: "success", danger: "danger", warning: "warning", neutral: null, "": null }, REG = { approved: "success", rejected: "danger", submitted: "warning" };
const LOOK = { appointment_confirmation: ["event_available", "success"], appointment_reminder: ["alarm", "info"], missed_call_follow_up: ["phone_missed", "warning"], lead_acknowledgement: ["person_add", "brand"] };

function Channels({ ctx }) {
  const { w } = ctx, id = w.id;
  const line = useLoad(() => read(supabase.from("business_phone_numbers").select("e164, status").eq("business_id", id)), [id]);
  const live = useLoad(() => ask("zella_messaging_status", { p_business_id: id }), [id]);
  const reg = useLoad(async () => ({ row: orThrow(await supabase.from("texting_registrations").select("status, submitted_at, approved_at, rejected_at, rejection_reason").eq("business_id", id).maybeSingle()) }), [id]);
  const mail = useLoad(() => ask("zella_business_email_status", { p_business_id: id }), [id]);
  const phone = line.data?.find((p) => p.status === "active"), v = reg.data && registrationView(reg.data.row), m = mail.data && senderSummary(mail.data);
  const failed = (x) => (x.error && !x.data ? "Not loaded" : "…");
  const texts = !v ? "" : v.status === "submitted" ? `Carrier registration submitted ${formatDate(reg.data.row.submitted_at, w.timezone)}` : v.status === "approved" ? (live.data?.texts ? "Sent from your Zella Voice number" : "Registered. Text sending isn't turned on yet") : v.status === "rejected" ? "The carriers requested changes" : "Carrier registration required";
  const go = (to) => () => ctx.onGo(to);
  return <Box title="Channels"><Rows>
    <Item stack icon="call" tint="info" title="Phone" note={phone ? formatPhoneUs(phone.e164) : line.data ? "Connected by the Zella Voice team" : ""}><Status tint={phone ? "success" : null}>{line.data ? (phone ? "Active" : "Not connected") : failed(line)}</Status><span className="tw:flex tw:gap-2">{phone && ctx.onTest && !ctx.stopped && <Button type="button" variant="outline" className={H} onClick={ctx.onTest}>Test call</Button>}<Button type="button" variant="outline" className={H} aria-label="Manage phone" onClick={go("settings/phone/numbers")}>Manage</Button></span></Item>
    <Item stack icon="sms" tint="warning" title="Text messaging" note={texts}><Status tint={v ? REG[v.status] : null}>{!v ? failed(reg) : v.status === "submitted" ? "In review" : v.status === "rejected" ? "Action required" : v.status === "approved" ? (live.data?.texts ? "Active" : "Approved") : "Not registered"}</Status><Button type="button" variant="outline" className={H} aria-label="View text messaging details" onClick={go("settings/messages/config")}>View details</Button></Item>
    <Item stack icon="mail" tint="success" title="Email" note={mail.data ? (mail.data.address ? `${mail.data.address}${live.data && !live.data.emails ? ". Email sending isn't turned on yet" : ""}` : `Sent as ${w.name} from Zella Voice${live.data && !live.data.emails ? ". Email sending isn't turned on yet" : ""}`) : ""}><Status tint={m ? TINT_OF[m.tone] : null}>{m ? (m.badge === "Not set up" ? "Default" : m.badge) : failed(mail)}</Status><Button type="button" variant="outline" className={H} aria-label="Manage email" onClick={go("settings/messages/business-email")}>Manage</Button></Item></Rows></Box>;
}

function Recordings({ ctx }) {
  const { w } = ctx, [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const load = useLoad(async () => { const [b, s] = await Promise.all([read(supabase.from("businesses").select("setup_data").eq("id", w.id).maybeSingle()), ask("zella_sensitive_industry", { p_business_id: w.id }).catch(() => null)]); return { on: Boolean(b?.setup_data?.privacy?.staff_read_call_content), state: callAccessState(s === null ? null : Boolean(s)) }; }, [w.id]);
  async function flip(on) { setBusy(true); setProblem(""); try { await ask("zella_set_call_content_access", { p_business_id: w.id, p_staff: on }); await load.reload(); ctx.onNotice(on ? "Staff can open recordings and transcripts." : "Staff access removed."); } catch (e) { setProblem(e.message); } setBusy(false); }
  return <Box title="Call recordings"><Loaded load={load} what="Recording access">{(d) => (d.state === "unknown" ? <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3"><p className={cn("tw:m-0 tw:text-sm", MUTED)}>{CALL_ACCESS_UNKNOWN}</p><Button type="button" variant="outline" className={H} onClick={load.reload}>Try again</Button></div>
    : d.state === "blocked" ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>Available to owners, admins and managers. Staff access isn&apos;t available in your industry.</p>
    : <Flip label="Staff access" note="Owners, admins and managers have access" checked={d.on} disabled={!ctx.edit || busy} onCheckedChange={flip} />)}</Loaded><Problem always>{problem}</Problem></Box>;
}

function Review({ ctx }) {
  const load = useLoad(async () => (await ask("zella_get_review_link", { p_business_id: ctx.w.id })) ?? "", [ctx.w.id]), [typed, setTyped] = useState(null), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  async function save(e) {
    e.preventDefault(); setBusy(true); setProblem("");
    try { await ask("zella_set_review_link", { p_business_id: ctx.w.id, p_url: typed.trim() }); await load.reload(); setTyped(null); ctx.onNotice(typed.trim() ? "Review link saved." : "Review link removed. Review requests stop."); } catch (x) { setProblem(x.message); }
    setBusy(false);
  }
  return <Box title="Review link" sub="Included in review requests"><Loaded load={load} what="The review link" rows={1}>{(link) => <form noValidate onSubmit={save} className="tw:flex tw:flex-col tw:gap-3"><div className="tw:flex tw:gap-2"><Input type="url" className={WIDE} aria-label="Review link" placeholder="https://" disabled={!ctx.edit || busy} value={typed ?? link} onChange={(e) => setTyped(e.target.value)} />{ctx.edit && <WriteButton type="submit" variant="outline" disabled={busy || typed === null || typed.trim() === link}>{busy ? "Saving…" : "Save"}</WriteButton>}</div><Problem always>{problem}</Problem></form>}</Loaded></Box>;
}

export function CommunicationTab({ ctx }) {
  const { w } = ctx, term = makeTerm(w), [picked, setPicked] = useState("appointment_confirmation"), [channel, setChannel] = useState("sms");
  const load = useLoad(async () => { const [b, rows] = await Promise.all([read(supabase.from("businesses").select("industry_id").eq("id", w.id).maybeSingle()), read(supabase.from("message_templates").select("id, business_id, industry_id, key, channel, locale, purpose, subject, body, version, status").or(`business_id.eq.${w.id},business_id.is.null`).order("key"))]); return templateRows(templatesForBusiness(rows, w.id, b?.industry_id ?? null)); }, [w.id]);
  const rows = load.data ?? [], main = MAIN_TEMPLATES.map((k) => rows.find((r) => r.key === k)).filter(Boolean), shown = main.length ? main : rows.slice(0, 4), one = rows.find((r) => r.key === picked) ?? shown[0], t = one?.all.find((x) => x.channel === channel) ?? one?.all[0], fill = (x) => sampleOf(x, { business: w.name, appointment: term("appointment"), service: term("service").toLowerCase() }), body = t && fill(t.body), parts = t?.channel === "sms" ? smsParts(body) : 0;
  return <Two left={<>
    <Channels ctx={ctx} />
    <Box title="Message templates" action={rows.length > shown.length && <Act label="View all message templates" onClick={() => ctx.onGo("settings/messages/templates")}>View all</Act>}><Loaded load={load} what="Message templates" rows={4}>{() => (shown.length ? <Rows>{shown.map((r) => { const [i, c] = LOOK[r.key] ?? ["chat", "info"]; return <Item key={r.key} icon={i} tint={c} title={humanize(r.key)} note={r.channels}><Button type="button" variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-pressed={one?.key === r.key} aria-label={`Preview ${humanize(r.key).toLowerCase()}`} onClick={() => setPicked(r.key)}>Preview</Button></Item>; })}</Rows> : <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No message templates</p>)}</Loaded></Box>
    <Links wide title="Related settings" ctx={ctx} items={[["Phone setup", "settings/phone/setup"], ["Connection status", "settings/phone/troubleshooting"], ["Consent and opt outs", "settings/crm/communication"], ["Sending rules", "settings/messages/rules"], ["Service recommendations", "settings/automations/suggestions"]]} /></>} right={<>
    {t && <Box title="Message preview" sub={`${humanize(one.key)}, sample details`} action={one.all.length > 1 && <Act onClick={() => setChannel(t.channel === "sms" ? "email" : "sms")}>{t.channel === "sms" ? "View email" : "View text"}</Act>}><div aria-live="polite" className="tw:flex tw:flex-col tw:gap-2 tw:rounded-2xl tw:bg-[var(--zella-info-bg)] tw:p-4">{t.subject && <p className="tw:m-0 tw:text-sm tw:font-semibold">{fill(t.subject)}</p>}<p className="tw:m-0 tw:self-start tw:rounded-2xl tw:rounded-bl-sm tw:bg-card tw:px-4 tw:py-3 tw:text-sm tw:leading-relaxed tw:whitespace-pre-line">{body}</p><span className={NOTE}>{parts ? `Text message, ${parts} ${parts === 1 ? "part" : "parts"}` : "Email"}</span></div></Box>}
    <Recordings ctx={ctx} /><Review ctx={ctx} /></>} />;
}
