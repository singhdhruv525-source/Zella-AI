// Messaging, Templates: the platform's texts and emails every business starts with, their industry and Spanish versions
// and the businesses' own copies (zella_admin_templates). A template opens beside the list: its wording, the variables
// it may use (inserted where the cursor is, COM-27), a preview with sample values, and for an admin who manages
// messaging Save as new version, Add industry or Spanish version and Retire, each with a reason, checked and audited by
// the database (zella_admin_template_save, _create, _retire). A template shows by its name in words, never its key.
import { useCallback, useMemo, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatDateTime } from "../../ownerFormat";
import { PAGE, rpc, useLoad, words } from "../adminOps";
import { NewVersion, RetireVersion, canRetire } from "../TemplateVersions";
import { templateName } from "./messagingKit.js";
import { Chips, Facts, Pager, ReasonDialog, Side } from "./parts.jsx";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const SAMPLE = { first_name: "Alex", business: "Sample Business", time: "3:00 PM", date: "Tuesday, March 4", service: "Consultation", appointment: "consultation",
  link: "https://example.com/link", staff: "Sam", phone: "(555) 010-0000", address: "1 Sample Street", amount: "$40.00", minutes: "15", reschedule_line: " Reply R to reschedule." };
const fill = (text, vars) => String(text ?? "").replace(/\{\{\s*([\w.]+)\s*\}\}/g, (all, k) => (k in vars ? vars[k] : `[${k}]`));
const forWho = (t) => (t.scope === "business" ? t.business_name : t.scope === "industry" ? `${t.industry_name} businesses` : "All businesses");

export function TemplatesTab({ options, say }) {
  const [f, setF] = useState({ q: "", channel: null, scope: "platform", offset: 0 });
  const [search, setSearch] = useState("");
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v, offset: 0 }));
  const list = useLoad(() => rpc("zella_admin_templates", { p_q: f.q || null, p_channel: f.channel, p_scope: f.scope, p_limit: PAGE, p_offset: f.offset }), [f]);
  const [open, setOpen] = useState(null);
  const saved = useCallback((text) => { say(typeof text === "string" ? text : "Saved as a new version. Messages use it from now on; earlier messages are unchanged."); setOpen(null); list.reload(); }, [say, list]);
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Platform templates are what every business starts with; an industry version replaces one for that industry. A business's own copy is changed by that business.</p>
      <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-3">
        <form role="search" onSubmit={(e) => { e.preventDefault(); set("q")(search.trim()); }}>
          <InputGroup className="tw:w-64 tw:max-w-full">
            <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
            <InputGroupInput type="search" aria-label="Search templates" placeholder="Name or wording" value={search} onChange={(e) => setSearch(e.target.value)} />
          </InputGroup>
        </form>
        <Chips label="Channel" chips={[["", "Texts and emails"], ["sms", "Texts"], ["email", "Emails"]]} value={f.channel ?? ""} onChange={(v) => set("channel")(v || null)} />
        <div className="tw:grid tw:gap-1">
          <label htmlFor="mt-scope" className="tw:text-xs tw:text-muted-foreground">Whose</label>
          <NativeSelect id="mt-scope" value={f.scope} onChange={(e) => set("scope")(e.target.value)}>
            <NativeSelectOption value="platform">Platform and industry</NativeSelectOption>
            <NativeSelectOption value="business">Business copies</NativeSelectOption>
            <NativeSelectOption value="all">All</NativeSelectOption>
          </NativeSelect>
        </div>
      </div>
      {list.error ? <StateView state="error" detail={`${list.error} Nothing was changed.`} onRetry={list.reload} />
        : list.loading && !list.data ? <StateView state="loading" />
          : !list.data?.rows?.length ? <StateView state="empty" title="No templates match" detail="Try other words, or another channel." />
            : (
              <Card className="tw:py-0"><CardContent className="tw:px-0">
                <Table>
                  <TableHeader><TableRow><TableHead>Template</TableHead><TableHead>For</TableHead><TableHead>Version</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
                  <TableBody>{list.data.rows.map((t) => (
                    <TableRow key={t.id}>
                      <TableCell className="tw:whitespace-normal">
                        <div className="tw:font-medium">{templateName(t.key)}</div>
                        <div className="tw:text-xs tw:text-muted-foreground">{t.channel === "sms" ? "Text" : "Email"}. {words(t.purpose)}{t.purpose === "marketing" ? ": only to customers who agreed" : ""}</div>
                      </TableCell>
                      <TableCell className="tw:whitespace-normal">{forWho(t)}{t.scope !== "business" && Number(t.business_copies) > 0 ? <div className="tw:text-xs tw:text-muted-foreground">{t.business_copies} businesses have their own copy</div> : null}</TableCell>
                      <TableCell><div>Version {t.version}</div><div className="tw:text-xs tw:text-muted-foreground">{formatDateTime(t.created_at)}</div></TableCell>
                      <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP} onClick={() => setOpen(t)} aria-label={`Open ${templateName(t.key)}`}>Open</Button></TableCell>
                    </TableRow>))}</TableBody>
                </Table>
                <Pager total={list.data.total} offset={f.offset} size={PAGE} onChange={(o) => setF((x) => ({ ...x, offset: o }))} />
              </CardContent></Card>
            )}
      {open && <TemplateSheet t={open} canEdit={list.data?.can_edit} options={options} onClose={() => setOpen(null)} onSaved={saved} />}
    </div>
  );
}

function TemplateSheet({ t, canEdit, options, onClose, onSaved }) {
  const [subject, setSubject] = useState(t.subject ?? "");
  const [body, setBody] = useState(t.body);
  const [confirm, setConfirm] = useState(false);
  const [adding, setAdding] = useState(false);
  const [retiring, setRetiring] = useState(false);
  const area = useRef(null);
  const editable = canEdit && t.scope !== "business";
  const used = useMemo(() => [...new Set([...(body + " " + subject).matchAll(/\{\{\s*([^}]*?)\s*\}\}/g)].map((m) => m[1]))], [body, subject]);
  const unknown = used.filter((v) => !t.variables.includes(v));
  const changed = body !== t.body || (t.channel === "email" && subject !== (t.subject ?? ""));
  const segments = t.channel === "sms" ? Math.max(1, Math.ceil(fill(body, SAMPLE).length / 160)) : null;
  // COM-27: the variable goes where the cursor is, not at the end
  const insert = (v) => {
    const el = area.current, at = el ? el.selectionStart ?? body.length : body.length, end = el ? el.selectionEnd ?? at : at;
    setBody((b) => `${b.slice(0, at)}{{${v}}}${b.slice(end)}`);
    requestAnimationFrame(() => { if (el) { el.focus(); el.setSelectionRange(at + v.length + 4, at + v.length + 4); } });
  };
  const name = `${templateName(t.key)}, ${t.channel === "sms" ? "text" : "email"}`;
  return (
    <Side title={name} description={`${forWho(t)}. Version ${t.version}.`} onClose={onClose}>
      <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone="success">In use</StatusBadge><StatusBadge tone="neutral">{words(t.purpose)}</StatusBadge></div>
      <Facts rows={[["Language", t.locale === "es-US" ? "Spanish (kept, not sent yet)" : "English"], ["For", forWho(t)],
        t.scope !== "business" ? ["Own copies", `${t.business_copies} businesses (not changed by saving here)`] : null]} />
      {t.channel === "email" && (
        <div className="tw:grid tw:gap-2"><Label htmlFor="tpl-subject">Subject</Label>
          <Input id="tpl-subject" className={TAP} value={subject} disabled={!editable} onChange={(e) => setSubject(e.target.value)} /></div>
      )}
      <div className="tw:grid tw:gap-2"><Label htmlFor="tpl-body">Message</Label>
        <Textarea id="tpl-body" ref={area} rows={6} value={body} disabled={!editable} maxLength={1600} onChange={(e) => setBody(e.target.value)} /></div>
      <div className="tw:flex tw:flex-wrap tw:gap-2" aria-label="Add a variable" role="group">
        {t.variables.map((v) => <Button key={v} type="button" variant="outline" size="sm" className={TAP} disabled={!editable} onClick={() => insert(v)}>+ {words(v)}</Button>)}
      </div>
      {unknown.length > 0 && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">Not available for this message: {unknown.map(words).join(", ")}</p>}
      <div className="tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3 tw:text-sm">
        <div className="tw:text-xs tw:text-muted-foreground">Preview with sample values</div>
        {t.channel === "email" && <div className="tw:font-medium">{fill(subject, SAMPLE)}</div>}
        <div className="tw:whitespace-pre-wrap">{fill(body, SAMPLE)}</div>
        <div className="tw:mt-1 tw:text-xs tw:text-muted-foreground">{body.length} characters{segments ? `, about ${segments} text ${segments === 1 ? "part" : "parts"}` : ""}. Preview only. Nothing is sent.</div>
      </div>
      {editable ? (
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button className={TAP} disabled={!changed || unknown.length > 0} onClick={() => setConfirm(true)}>Save as new version</Button>
          <Button variant="outline" className={TAP} disabled={!changed} onClick={() => { setBody(t.body); setSubject(t.subject ?? ""); }}>Undo changes</Button>
          {t.scope === "platform" && <Button variant="outline" className={TAP} onClick={() => setAdding(true)}>Add industry or Spanish version</Button>}
          {canRetire(t) && <Button variant="ghost" className={TAP} onClick={() => setRetiring(true)}>Retire</Button>}
        </div>
      ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{t.scope === "business" ? "This is the business's own copy; they change it in their app." : "Your admin role can see templates but not change them."}</p>}
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Each change asks for a reason and is recorded.</p>
      {editable && adding && <NewVersion t={t} industries={options?.industries ?? []} onCancel={() => setAdding(false)} onDone={onSaved} />}
      {retiring && <RetireVersion t={t} onClose={() => setRetiring(false)} onDone={onSaved} />}
      <ReasonDialog open={confirm} title={`Save ${name}?`} confirmLabel="Save" onClose={() => setConfirm(false)}
        onConfirm={async (reason) => { await rpc("zella_admin_template_save", { p_id: t.id, p_subject: subject, p_body: body, p_reason: reason }); onSaved(); }}>
        Version {t.version} is archived and version {t.version + 1} is used from now on{t.scope === "industry" ? ` for ${t.industry_name} businesses` : " for every business without its own copy"}.
      </ReasonDialog>
    </Side>
  );
}
