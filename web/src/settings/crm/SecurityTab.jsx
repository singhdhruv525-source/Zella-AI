// Settings, Security: approvals, who changed what, Zella Voice support's access, how long data is kept, customers' data requests, the legal documents and deleting the business.
import { useState } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Icon } from "@/Icon";
import { useLoad } from "../../BusinessShared";
import { timeAgo } from "../../businessTime";
import { humanize } from "../../copy/labels";
import { formatDate, formatDateTime } from "../../lib/format";
import { supabase } from "../../supabase";
import { Act, Box, Dot, Facts, H, Item, Links, Loaded, MUTED, NOTE, Rows, Status, Two, WriteButton } from "./parts";
import { ask, read } from "./settingsApi";
import { logLook, logTitle } from "./settingsModel";

const None = ({ children }) => <p className={cn("tw:m-0 tw:text-sm", MUTED)}>{children}</p>;
function Approvals({ ctx }) {
  const load = useLoad(() => ask("zella_pending_approvals", { p_business_id: ctx.w.id }), [ctx.w.id]), [busy, setBusy] = useState("");
  async function decide(a, yes) { setBusy(a.id); try { await ask("zella_decide_approval", { p_approval_id: a.id, p_approve: yes }); ctx.onNotice(yes ? "Request approved." : "Request declined."); } catch (e) { ctx.onNotice(e.message); } await load.reload(); setBusy(""); }
  return <Box title="Approval requests" sub="Sensitive actions require approval from a second person"><Loaded load={load} what="Approval requests" rows={1}>{(rows) => (!rows?.length ? <None>No pending requests</None> : <Rows>{rows.map((a) => <Item key={a.id} stack icon="verified_user" tint="warning" title={`${humanize(a.action)}${a.details?.name ? `: ${a.details.name}` : ""}`} note={`Requested ${timeAgo(a.created_at)}${a.mine ? " by you" : ""}. Expires ${formatDateTime(a.expires_at, ctx.w.timezone)}`}>{a.mine ? <Status tint="warning">Awaiting approval</Status> : <span className="tw:flex tw:gap-2"><Button type="button" variant="ghost" className={H} disabled={busy === a.id} onClick={() => decide(a, false)}>Decline</Button><WriteButton always disabled={busy === a.id} onClick={() => decide(a, true)}>Approve</WriteButton></span>}</Item>)}</Rows>)}</Loaded></Box>;
}
function Log({ ctx }) {
  const load = useLoad(() => ask("zella_security_log", { p_business_id: ctx.w.id, p_limit: 6 }), [ctx.w.id]);
  return <Box title="Security log" action={<Act label="View all security events" onClick={() => ctx.onGo("settings/security/audit")}>View all</Act>}><Loaded load={load} what="The security log" rows={4}>{(rows) => (!rows?.length ? <None>No events</None> : <ol className="tw:m-0 tw:list-none tw:p-0">{rows.map((a, n) => { const [icon, tint] = logLook(a.action); return <li key={a.id} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><Dot icon={icon} tint={tint} />{n < rows.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div><div className={cn("tw:flex tw:flex-wrap tw:justify-between tw:gap-x-4 tw:text-sm", n < rows.length - 1 && "tw:pb-6")}><p className="tw:m-0 tw:min-w-0"><span className="tw:font-medium">{logTitle(a, humanize)}</span><span className={cn("tw:block tw:pt-0.5 tw:break-all", MUTED)}>{a.who}</span></p><time dateTime={a.at} title={formatDateTime(a.at, ctx.w.timezone)} className={cn(NOTE, "tw:leading-5")}>{timeAgo(a.at)}</time></div></li>; })}</ol>)}</Loaded></Box>;
}
function Support({ ctx }) {
  const load = useLoad(() => ask("zella_support_access_list", { p_business: ctx.w.id }), [ctx.w.id]);
  return <Box title="Support access"><Loaded load={load} what="Support access" rows={1}>{(all) => { const open = (all ?? []).filter((g) => g.state === "open"); return <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon={open.length ? "lock_open" : "lock"} tint={open.length ? "warning" : "success"} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{open.length ? "Access active" : "No active access"}</span><span className={NOTE}>{open.length ? `Until ${formatDateTime(open[0].expires_at, ctx.w.timezone)}` : "Granted for 2 hours per support request"}</span></span>{open.length > 0 && <Button type="button" variant="outline" className={H} aria-label="Manage support access" onClick={() => ctx.onGo("settings/security/audit")}>Manage</Button>}</div>; }}</Loaded></Box>;
}
function Requests({ ctx }) {
  const load = useLoad(async () => { const { count, error } = await supabase.from("data_rights_requests").select("id", { count: "exact", head: true }).eq("business_id", ctx.w.id).eq("status", "open"); if (error) throw error; return { count: count ?? 0 }; }, [ctx.w.id]);
  return <Box title="Data requests" action={<Act label="View all data requests" onClick={() => ctx.onGo("settings/security/requests")}>View all</Act>}><Loaded load={load} what="Data requests" rows={1}>{(d) => <Facts rows={[["Open requests", String(d.count)]]} />}</Loaded><Button type="button" variant="outline" className={H} onClick={() => ctx.onGo("settings/crm/export")}><Icon name="download" size="sm" />Export data</Button></Box>;
}
function Legal({ ctx }) {
  const load = useLoad(async () => { const [docs, yes] = await Promise.all([read(supabase.from("legal_documents").select("id, title, effective_at, requires_acceptance").order("kind")), read(supabase.from("legal_acceptances").select("document_id, accepted_at").eq("business_id", ctx.w.id))]); return docs.map((d) => ({ ...d, at: yes.find((a) => a.document_id === d.id)?.accepted_at })); }, [ctx.w.id]);
  return <Box title="Legal documents"><Loaded load={load} what="Legal documents">{(docs) => (!docs.length ? <None>No documents published</None> : <Rows>{docs.map((d) => <Item key={d.id} title={d.title} note={d.at ? `Accepted ${formatDate(d.at, ctx.w.timezone)}` : d.requires_acceptance ? "Acceptance required" : `Effective ${formatDate(d.effective_at, ctx.w.timezone)}`}><Button type="button" variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label={`View ${d.title}`} onClick={() => ctx.onGo("settings/security/legal")}>View</Button></Item>)}</Rows>)}</Loaded></Box>;
}
function Remove({ ctx }) {
  const load = useLoad(async () => (await ask("zella_business_deletion_status", { p_business_id: ctx.w.id })) ?? {}, [ctx.w.id]);
  return <Box title="Delete business"><Loaded load={load} what="The deletion status" rows={1}>{(d) => <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><p className={cn("tw:m-0 tw:min-w-0 tw:flex-1 tw:basis-56 tw:text-sm", MUTED)}>{d.status === "requested" ? `Requested ${formatDate(d.requested_at, ctx.w.timezone)}. Awaiting confirmation from Zella Voice.` : d.status === "confirmed" ? `All data is deleted on ${formatDate(d.purge_after, ctx.w.timezone)}.` : d.status ? "The account is frozen. Zella Voice will contact you." : "All data is permanently deleted 30 days after Zella Voice confirms the request."}</p>
    <Button type="button" variant="outline" className={cn(H, !d.status && "tw:text-destructive")} onClick={() => ctx.onGo("settings/security/delete")}>{d.status ? "View request" : "Delete business"}</Button></div>}</Loaded></Box>;
}

export function SecurityTab({ ctx }) {
  return <Two left={<>{ctx.manage && <Approvals ctx={ctx} />}{ctx.manage && <Log ctx={ctx} />}{!ctx.manage && <Legal ctx={ctx} />}{ctx.w.role === "owner" && <Remove ctx={ctx} />}</>} right={<>
    {ctx.manage && <Support ctx={ctx} />}
    <Box title="Data retention" action={<Act label="View data retention details" onClick={() => ctx.onGo("settings/security/privacy")}>Details</Act>}><Facts rows={[["Call recordings", "30 days"], ["Call transcripts", "90 days"]]} /><p className={NOTE}>Automatic deletion isn&apos;t turned on yet. Some plans keep recordings longer.</p></Box>
    {ctx.manage && <Requests ctx={ctx} />}{ctx.manage && <Legal ctx={ctx} />}
    <Links title="Related settings" ctx={ctx} items={[["Password and two step sign in", "settings/me/security"], ["Roles and permissions", "settings/team/roles"], ["Spam protection", "spam"]]} /></>} />;
}
