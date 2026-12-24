import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { personName } from "../BusinessUI";
import { loadPeople, useLoad } from "../BusinessShared";
import { formatDay } from "../businessTime";
import { useSettled } from "../crm/paging";
import { replyBlock } from "../crm/inbox";
import { supabase } from "../supabase";
import { Composer } from "./Composer";
import { PersonAvatar } from "./ConversationPane";
import { draftKey, listName, saveDraft } from "./messageModel";
import { useDraft } from "./useDraft";

const FOUND = 8;

async function latestConsents(businessId, customerId) {
  const { data, error } = await supabase.from("contact_consents").select("channel, status, recorded_at").eq("business_id", businessId).eq("customer_id", customerId).eq("purpose", "transactional")
    .in("channel", ["sms", "email"]).order("recorded_at", { ascending: false }).limit(50);
  if (error) throw error;
  const latest = {};
  for (const c of data ?? []) latest[c.channel] ??= c.status;
  return latest;
}

// Write to someone first: choose them, text or email, then the message. Closing keeps what was written. The server joins it
// to their open conversation on that channel, or opens one, and refuses anyone who opted out.
export function NewMessage({ open, onOpenChange, workspace, userId, integrations, onRetryIntegrations, client, clients, onSent }) {
  const key = draftKey(userId, workspace.id, "new");
  const d = useDraft(key);
  const locked = d.state === "sending" || d.state === "unsure";
  const [search, setSearch] = useState("");
  const words = useSettled(search.trim());
  const found = useLoad(async () => {
    if (!open || d.customer || words.length < 2) return null;
    const { data, error } = await supabase.rpc("zella_clients_page", { p_business_id: workspace.id, p_query: words, p_limit: FOUND });
    if (error) throw error;
    return { words, rows: data?.rows ?? [], total: Number(data?.total) || 0 };
  }, [open, workspace.id, words, d.customer]);
  // their contact preferences as they are now, not as the search found them
  const person = useLoad(async () => (open && d.customer ? { id: d.customer, row: (await loadPeople([d.customer]))[d.customer] ?? null, consents: await latestConsents(workspace.id, d.customer) } : null), [open, workspace.id, d.customer]);
  const known = person.data?.id === d.customer ? person.data : null;
  const personStatus = person.error ? "failed" : !known || person.loading ? "loading" : "ok";
  const block = (channel) => replyBlock({ channel, person: known?.row, personStatus, integrations })
    ?? (known?.consents[channel] === "opted_out" ? { text: `This person opted out of ${channel === "sms" ? "texts" : "emails"}.` } : null);
  // a text unless only email can go; fixed as soon as it is chosen or being sent
  const channel = d.channel ?? (personStatus === "ok" && block("sms") && !block("email") ? "email" : "sms");
  const why = d.customer ? block(channel) : null;
  const choose = (p) => saveDraft(key, { customer: p?.id ?? null, name: p ? listName(personName(p)) : "", channel: null, error: "" });

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="zv tw:max-h-[90dvh] tw:gap-4 tw:overflow-y-auto">
        <DialogHeader>
          <DialogTitle>New message</DialogTitle>
          <DialogDescription>One text or email to one of your {clients}. Nothing goes to anyone who opted out.</DialogDescription>
        </DialogHeader>
        {!d.customer ? (
          <div className="tw:flex tw:flex-col tw:gap-2">
            <InputGroup className="tw:min-h-[var(--zella-tap-min)]"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" value={search} onChange={(e) => setSearch(e.target.value)} aria-label={`Find a ${client}`} placeholder={`Find a ${client} by name, phone or email`} autoFocus /></InputGroup>
            <div aria-live="polite">
              {words.length < 2 ? <p className="tw:m-0 tw:py-2 tw:text-sm tw:text-muted-foreground">Type at least 2 letters.</p>
                : found.error ? <StateView state="error" title="The search didn't work" onRetry={found.reload} />
                : found.loading || found.data?.words !== words ? <StateView state="loading" rows={2} />
                : !found.data.rows.length ? <p className="tw:m-0 tw:py-2 tw:text-sm tw:text-muted-foreground">No one matches. Add them under {clients} first.</p> : (
                  <>
                    <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
                      {found.data.rows.map((p) => {
                        const name = listName(personName(p));
                        return <li key={p.id}><Button variant="ghost" className="tw:h-auto tw:min-h-14 tw:w-full tw:justify-start tw:gap-3 tw:text-left tw:whitespace-normal" onClick={() => choose(p)}><PersonAvatar name={name} known={name !== "No name yet"} /><span><span className="tw:block">{name}</span><span className="tw:block tw:text-xs tw:font-normal tw:text-muted-foreground">{p.company_name && p.company_name !== name ? `${p.company_name} · ` : ""}{p.created_at ? `Added ${formatDay(p.created_at, workspace.timezone)}` : ""}</span></span></Button></li>;
                      })}
                    </ul>
                    {found.data.total > FOUND && <p className="tw:m-0 tw:pt-2 tw:text-xs tw:text-muted-foreground">The first {FOUND} of {found.data.total}. Type more to narrow it down.</p>}
                  </>
                )}
            </div>
          </div>
        ) : (
          <>
            <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><p className="tw:m-0 tw:min-w-0 tw:text-sm tw:break-words">To <span className="tw:font-semibold">{d.name}</span></p><Button variant="outline" size="sm" disabled={locked} onClick={() => choose(null)}>Change</Button></div>
            <RadioGroup value={channel} disabled={locked} onValueChange={(v) => saveDraft(key, { channel: v, error: "" })} aria-label="Send by" className="tw:flex tw:gap-4">
              {[["sms", "Text"], ["email", "Email"]].map(([v, t]) => <Label key={v} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-2"><RadioGroupItem value={v} />{t}</Label>)}
            </RadioGroup>
            {why && !locked && <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><p role="status" className="tw:m-0">{why.text}</p>{why.retry && <Button variant="outline" size="sm" onClick={() => { if (person.error) person.reload(); onRetryIntegrations(); }}>Try again</Button>}</div>}
            <Composer id={key} channel={channel} label={`Message to ${d.name}`} subjectHint="Subject" disabled={Boolean(why) && !locked}
              hint={`${channel === "sms" ? "New texts are sent between 9 AM and 7 PM. Outside these hours, they are scheduled for 9 AM." : "Emails are sent immediately."} Customers who opted out never receive messages.`}
              send={(request, x) => { if (!x.channel) saveDraft(key, { channel }); return supabase.rpc("zella_message_send", { p_business_id: workspace.id, p_request_id: request, p_customer_id: x.customer, p_channel: channel, p_body: x.body.trim(), p_subject: channel === "email" ? x.subject?.trim() || null : null }); }}
              onSent={(answer) => { setSearch(""); onSent(answer); }} />
          </>
        )}
      </DialogContent>
    </Dialog>
  );
}
