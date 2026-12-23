// Messaging, Delivery: texts and emails in one list (owner, 20 Dec 2026). All shows the newest page of each, newest
// first; Texts or Emails pages through that one channel. Search, period, business, status, direction and type filter
// it on the server (zella_admin_messages). A customer shows only masked: a text's number by its last digits through
// textParty (D-292), an email address as "j…@example.com" (sql/zella_admin_email_mask.sql). A row opens its detail
// (zella_admin_message_detail): its words open only for an admin allowed to read them (recorded in the activity log),
// and Send again (zella_admin_message_retry, comms.manage) asks for a reason.
import { useCallback, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatDateTime } from "../../ownerFormat";
import { EmptyValue } from "../adminOps.jsx";
import { textParty } from "../../lib/callerNumber.js";
import { PAGE, PERIODS, can, rpc, since, useLoad } from "../adminOps";
import { CHANNELS, STATUSES, channelsFor, kindWords, mergeNewest, statusWords } from "./messagingKit.js";
import { Chips, Facts, Pager, ReasonDialog, Side } from "./parts.jsx";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const KINDS = { sms: ["reminder", "follow_up", "staff_alert", "inbound", "other"], email: ["reminder", "follow_up", "owner_email", "inbound", "other"] };
const Status = ({ s }) => { const w = statusWords(s); return <StatusBadge tone={w.tone}>{w.word}</StatusBadge>; };
// who it is with, masked by the database: a text through textParty, an email as the server sent it
const party = (r) => (r.channel === "sms" ? textParty(r, r.direction === "inbound" ? "from" : "to") : (r.direction === "inbound" ? r.from : r.to)) ?? "Not recorded";

function Select({ id, label, value, onChange, options, any = "All" }) {
  return (
    <div className="tw:grid tw:gap-1">
      <label htmlFor={id} className="tw:text-xs tw:text-muted-foreground">{label}</label>
      <NativeSelect id={id} value={value ?? ""} onChange={(e) => onChange(e.target.value || null)}>
        {any !== null && <NativeSelectOption value="">{any}</NativeSelectOption>}
        {options.map(([v, t]) => <NativeSelectOption key={v} value={v}>{t}</NativeSelectOption>)}
      </NativeSelect>
    </div>
  );
}

export function DeliveryTab({ channel, onChannel, failedOnly, me, options, say, onOpenBusiness }) {
  const [f, setF] = useState({ days: 30, business: null, status: failedOnly ? "failed" : null, direction: null, kind: null, q: "", offset: 0 });
  const [search, setSearch] = useState("");
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v, offset: 0 }));
  const one = channel === "sms" || channel === "email";
  const read = useCallback((ch, offset) => rpc("zella_admin_messages", {
    p_channel: ch, p_from: since(f.days), p_to: null, p_business: f.business, p_status: f.status, p_direction: f.direction, p_kind: one ? f.kind : null,
    p_q: f.q || null, p_limit: PAGE, p_offset: offset,
  }), [f, one]);
  const list = useLoad(async () => {
    const chs = channelsFor(channel);
    const answers = await Promise.all(chs.map((ch) => read(ch, one ? f.offset : 0)));
    return { rows: mergeNewest(answers.map((a, i) => ({ channel: chs[i], rows: a?.rows }))), totals: answers.map((a) => Number(a?.total) || 0) };
  }, [channel, f]);
  const [open, setOpen] = useState(null);   // { channel, id }
  const total = list.data ? list.data.totals.reduce((a, b) => a + b, 0) : null;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Chips label="Show" chips={CHANNELS} value={channel} onChange={onChannel} />
      <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-3">
        <form role="search" className="tw:grid tw:gap-1" onSubmit={(e) => { e.preventDefault(); set("q")(search.trim()); }}>
          <label htmlFor="md-q" className="tw:text-xs tw:text-muted-foreground">Search</label>
          <InputGroup className="tw:w-72 tw:max-w-full">
            <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
            <InputGroupInput id="md-q" type="search" value={search} onChange={(e) => setSearch(e.target.value)} placeholder={channel === "email" ? "Full email address or subject" : channel === "sms" ? "At least 4 digits" : "At least 4 digits, or a full email address"} />
          </InputGroup>
        </form>
        <Select id="md-period" label="Period" value={String(f.days)} any={null} onChange={(v) => set("days")(Number(v))} options={PERIODS.map(([d, l]) => [String(d), l])} />
        <Select id="md-biz" label="Business" value={f.business} onChange={set("business")} options={(options?.businesses ?? []).map((b) => [b.id, b.name])} />
        <Select id="md-status" label="Status" value={f.status} onChange={set("status")} options={STATUSES.map((s) => [s, statusWords(s).word])} />
        <Select id="md-dir" label="Direction" value={f.direction} onChange={set("direction")} options={[["outbound", "Sent"], ["inbound", "Received"]]} />
        {one && <Select id="md-kind" label="Type" value={f.kind} onChange={set("kind")} options={KINDS[channel].map((k) => [k, kindWords(k)])} />}
      </div>
      {list.error ? <StateView state="error" detail={`${list.error} Nothing was changed.`} onRetry={list.reload} />
        : list.loading && !list.data ? <StateView state="loading" />
          : !list.data.rows.length ? (
            <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
              <Icon name="forum" />
              <div className="tw:font-semibold">No messages match</div>
              <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">No {channel === "sms" ? "texts" : channel === "email" ? "emails" : "texts or emails"} in this period match these filters. Each one shows here with its business and what happened; a customer shows only masked.</p>
            </CardContent></Card>
          ) : (
            <Card className="tw:py-0"><CardContent className="tw:px-0">
              <Table>
                <TableHeader><TableRow><TableHead>When</TableHead><TableHead>Business</TableHead><TableHead>Message</TableHead><TableHead>Status</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
                <TableBody>{list.data.rows.map((r) => (
                  <TableRow key={`${r.channel}-${r.id}`}>
                    <TableCell className="tw:whitespace-nowrap">{r.created_at ? formatDateTime(r.created_at) : <EmptyValue label="Not recorded" />}</TableCell>
                    <TableCell className="tw:whitespace-normal"><div>{r.business_name}</div><div className="tw:text-xs tw:text-muted-foreground">{r.channel === "sms" ? "Text" : "Email"}. {r.direction === "inbound" ? "From" : "To"} {party(r)}</div></TableCell>
                    <TableCell className="tw:whitespace-normal"><div>{r.channel === "email" && r.subject ? r.subject : kindWords(r.kind)}</div>{r.error && <div className="tw:text-xs tw:text-[var(--zella-danger)]">{r.error}</div>}</TableCell>
                    <TableCell><Status s={r.status} /></TableCell>
                    <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP} onClick={() => setOpen({ channel: r.channel, id: r.id })}>Open</Button></TableCell>
                  </TableRow>))}</TableBody>
              </Table>
              {one ? <Pager total={total} offset={f.offset} size={PAGE} onChange={(o) => setF((x) => ({ ...x, offset: o }))} />
                : total > list.data.rows.length && <p className="tw:m-0 tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">The newest {PAGE} texts and {PAGE} emails, newest first. Choose Texts or Emails to see more.</p>}
            </CardContent></Card>
          )}
      {open && <MessageSheet channel={open.channel} id={open.id} me={me} onClose={() => setOpen(null)} onOpenBusiness={onOpenBusiness}
        onRetried={() => { say("Put back in the queue. It is sent on the next run, after consent and quiet hours are checked again."); list.reload(); }} />}
    </div>
  );
}

function MessageSheet({ channel, id, me, onClose, onOpenBusiness, onRetried }) {
  const [withContent, setWithContent] = useState(false);
  const [retry, setRetry] = useState(false);
  const d = useLoad(() => rpc("zella_admin_message_detail", { p_channel: channel, p_id: id, p_with_content: withContent }), [channel, id, withContent]);
  const m = d.data?.message;
  const manage = can(me, "comms.manage");
  const email = channel === "email";
  return (
    <Side title={email ? "Email" : "Text"} description={m ? `${m.business_name}. ${m.direction === "inbound" ? "Received" : "Sent"}.` : undefined} onClose={onClose}>
      {d.error && !m ? <StateView state="error" detail={`${d.error} Nothing was changed.`} onRetry={d.reload} /> : !m ? <StateView state="loading" rows={3} /> : (
        <>
          <Facts rows={[
            ["Business", onOpenBusiness ? <Button key="b" variant="link" className="tw:h-auto tw:p-0" onClick={() => onOpenBusiness(m.business_id)}>{m.business_name}</Button> : m.business_name],
            ["Direction", m.direction === "inbound" ? "Received" : "Sent"],
            ["To", email ? m.to : textParty(m, "to")], ["From", email ? m.from : textParty(m, "from")],
            m.subject ? ["Subject", m.subject] : null,
            ["Status", <Status key="s" s={m.status} />],
            m.meta?.error || m.meta?.failure_reason ? ["Problem", m.meta.error ?? m.meta.failure_reason] : null,
            m.meta?.reminder_id ? ["Sent for", "Appointment reminder"] : m.meta?.task_id ? ["Sent for", "Follow up"] : null,
          ]} />
          <div>
            <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">Timeline</h3>
            <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0 tw:text-sm">
              {[["Recorded", m.created_at], ["Accepted by the service", m.sent_at], ["Delivered", m.delivered_at]].filter(([, t]) => t).map(([l, t]) => <li key={l}><span className="tw:font-medium">{l}</span> <span className="tw:text-muted-foreground">{formatDateTime(t)}</span></li>)}
              {(d.data.events ?? []).map((e, i) => <li key={i}><span className="tw:font-medium">{statusWords(String(e.type).replace("email.", "")).word}</span> <span className="tw:text-muted-foreground">{formatDateTime(e.at)}</span></li>)}
            </ol>
          </div>
          <div>
            <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">Message</h3>
            {!d.data.content_allowed ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Your admin role can't open message content.</p>
              : !d.data.content ? <Button variant="outline" className={TAP} onClick={() => setWithContent(true)}>Show the message (recorded in the activity log)</Button>
                : <pre className="tw:m-0 tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3 tw:text-sm">{d.data.content.body ?? "(empty)"}</pre>}
          </div>
          <div>
            <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">Send again</h3>
            {d.data.retry?.ok
              ? manage ? <Button className={TAP} onClick={() => setRetry(true)}>Send again</Button> : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">An admin who manages messaging can send it again.</p>
              : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Can't send it again: {d.data.retry?.why ?? "not available"}</p>}
          </div>
        </>
      )}
      <ReasonDialog open={retry} title="Send this message again?" confirmLabel="Put back in the queue" onClose={() => setRetry(false)}
        onConfirm={async (reason) => { await rpc("zella_admin_message_retry", { p_channel: channel, p_id: id, p_reason: reason }); d.reload(); onRetried(); }}>
        Its {d.data?.retry?.source === "reminder" ? "appointment reminder" : "follow up"} goes back in the queue (tried {d.data?.retry?.attempts ?? 0} times so far). The sender checks consent, opt outs and quiet hours again. The same message can't be sent twice.
      </ReasonDialog>
    </Side>
  );
}
