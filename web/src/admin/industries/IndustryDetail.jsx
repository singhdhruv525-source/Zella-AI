// One industry's page (owner approved mock-up of 20 Dec 2026, industry-v2-*): a head card with its picture, status and
// tags (Change launch status for a Zella Voice owner), and tabs. Words, AI receptionist wording, modules and
// automations edit one draft that Save changes sends with industry_save (direct: it reaches the industry's businesses at
// once; switching a module off first lists who loses it and asks for a reason). Safety lines, launch status, sensitive
// and offering save on their own, each with a reason and in Audit logs.
import { useEffect, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../wizard/api";
import { navigate } from "../../router";
import { EmptyValue, friendlyError } from "../adminOps.jsx";
import { businessWord, modulesLosingUsers, switchesOff } from "../../industryModules";
import { CATALOG } from "../../automationCatalog";
import { emptyAutomations } from "../../industryAutomations";
import { ReasonConfirm } from "../../ui/ConfirmPopup";
import IndustryArt from "../spaces/IndustryArt.jsx";
import IdentityEditor from "../spaces/IdentityEditor.jsx";
import IndustryRecords from "../../IndustryRecords";
import { formatDateTime } from "../../ownerFormat.js";
import { BOOKING_WORDS, INDUSTRY_TABS, draftChanged, industryPath, launchWords, startsWith, toDraft } from "./industries.js";
import { IndustryTags } from "./IndustryParts.jsx";
import { IndustryCrm } from "./IndustryCrm.jsx";
import { LaunchDialog, SafetyLines } from "./IndustryDialogs.jsx";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const TERM_ROWS = [["customer", "customers", "Customer"], ["staff", "staff_plural", "Team member"], ["service", "services", "Service"],
  ["appointment", "appointments", "Appointment"], ["job", "jobs", "Job"], ["visit", "visits", "Visit"]];
const VOICE_FIELDS = [["caller_role", "The caller is a", "Patient"], ["staff_role", "The team member is a", "Provider"],
  ["booking_action", "A booking is a", "Appointment"], ["primary_service", "The main service is", "Treatment"]];
const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : s);

function Facts({ rows }) {
  return (
    <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
      {rows.map(([k, v]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0 tw:min-w-0 tw:text-right">{v === null || v === undefined || v === "" ? <EmptyValue /> : v}</dd></div>)}
    </dl>
  );
}

function Head({ industry, owner, onLaunch }) {
  const n = industry.businessCount;
  return (
    <>
      <nav aria-label="Breadcrumb" className="tw:text-sm tw:text-muted-foreground">
        <button type="button" className="tw:min-h-[var(--zella-tap-min)] tw:underline" onClick={() => navigate(industryPath(null))}>Industries</button> / {industry.name}
      </nav>
      <Card className="tw:overflow-hidden tw:py-0">
        <CardContent className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:p-5">
          <div className="tw:h-20 tw:shrink-0 tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)]" style={{ width: 120 }}>
            <IndustryArt identity={industry.identity} className="tw:size-full" />
          </div>
          <div className="tw:min-w-0 tw:flex-1">
            <IndustryTags industry={industry} />
            <h1 tabIndex={-1} className="tw:m-0 tw:mt-1 tw:text-2xl tw:font-semibold">{industry.name}</h1>
            <p className="tw:m-0 tw:text-muted-foreground">{BOOKING_WORDS[industry.bookingModel] ?? "Booking not set"}. {n ? `${businessWord(n)}.` : "No businesses yet."}</p>
          </div>
          {owner && industry.launchState != null && (
            <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={onLaunch}><Icon name="flag" size="sm" /> Change launch status</Button>
          )}
        </CardContent>
      </Card>
    </>
  );
}

function Tabs({ industry, tab }) {
  return (
    <div role="tablist" aria-label={`${industry.name} sections`} className="tw:flex tw:gap-1 tw:overflow-x-auto tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-1">
      {INDUSTRY_TABS.map(([k, t]) => (
        <button key={k} type="button" role="tab" aria-selected={k === tab} onClick={() => navigate(industryPath(industry.slug, k))}
          className={`tw:min-h-[var(--zella-tap-min)] tw:shrink-0 tw:rounded-[calc(var(--zella-radius-control)-2px)] tw:px-3 tw:text-sm ${k === tab ? "tw:bg-card tw:font-semibold tw:shadow-sm" : "tw:text-muted-foreground"}`}>{t}</button>
      ))}
    </div>
  );
}

function SaveBar({ dirty, saving, onDiscard, onSave, canSave }) {
  if (!dirty) return null;
  return (
    <div className="tw:sticky tw:bottom-4 tw:z-10 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:bg-card tw:p-4 tw:shadow-[var(--zella-shadow-md)]">
      <span className="tw:text-sm">{canSave ? "Unsaved changes. Saving reaches the industry's businesses at once; a business keeps anything it changed itself." : "Changes need the configuration permission to save."}</span>
      <span className="tw:flex tw:gap-2">
        <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={saving} onClick={onDiscard}>Discard</Button>
        <Button className="tw:min-h-[var(--zella-tap-min)]" disabled={saving || !canSave} onClick={onSave}>{saving ? "Saving" : "Save changes"}</Button>
      </span>
    </div>
  );
}

// ---------- Overview ----------
function Overview({ industry, owner, canConfigure, onOpenBusinesses, onSensitive, onActive, busy }) {
  const closed = industry.launchState === "not_launched" || industry.launchState === "pilot";
  return (
    <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        {closed && (
          <Alert><Icon name="lock" size="sm" />
            <AlertTitle>{industry.launchState === "pilot" ? `Only pilot businesses can choose ${industry.name}` : `New businesses can't choose ${industry.name} yet`}</AlertTitle>
            <AlertDescription>{industry.regulated ? "It's a regulated industry. " : ""}A Zella Voice owner changes its launch status{industry.regulated ? ", after legal review of calling, texting and recording" : ""}. Businesses already in it keep working.</AlertDescription></Alert>
        )}
        {industry.is_active === false && (
          <Alert><Icon name="block" size="sm" /><AlertTitle>{industry.name} isn't offered</AlertTitle>
            <AlertDescription>New businesses can't choose it. The {businessWord(industry.businessCount)} already in it keep working.</AlertDescription></Alert>
        )}
        <Card>
          <CardHeader><H2>What every {industry.name} business starts with</H2><CardDescription>Copied into a business when it's created. A business keeps anything it changed itself.</CardDescription></CardHeader>
          <CardContent><Facts rows={startsWith(industry)} /></CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Businesses</H2>
            <CardDescription>{industry.businessCount ? `${businessWord(industry.businessCount)} use ${industry.name}.` : `No business uses ${industry.name} yet.`}</CardDescription>
            {industry.businessCount > 0 && onOpenBusinesses && <CardAction><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={onOpenBusinesses}>See them</Button></CardAction>}
          </CardHeader>
        </Card>
      </div>
      <div className="tw:flex tw:flex-col tw:gap-4">
        <Card>
          <CardHeader><H2>Privacy</H2></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
            <Facts rows={[["Regulated", industry.regulated === true ? "Yes" : industry.regulated === false ? "No" : "Not known"],
              ["Sensitive", industry.sensitive === true ? "Yes" : industry.sensitive === false ? "No" : "Not known"]]} />
            <p className="tw:m-0 tw:text-muted-foreground">{industry.sensitive ? "Staff never see call transcripts; follow ups are drafts a person approves." : "Staff may see call transcripts where the business owner allows it."}</p>
            {owner && typeof industry.sensitive === "boolean"
              ? <div><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={busy} onClick={onSensitive}>{industry.sensitive ? "Turn off sensitive" : "Make sensitive"}</Button></div>
              : <p className="tw:m-0 tw:text-muted-foreground">Only a Zella Voice owner changes this.</p>}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Who changes what</H2></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            <p className="tw:m-0"><span className="tw:font-medium">A Zella Voice owner:</span> launch status, sensitive, safety lines.</p>
            <p className="tw:m-0"><span className="tw:font-medium">Admins with configuration:</span> words, modules, records, automations, look, offering.</p>
          </CardContent>
        </Card>
        {canConfigure && (
          <Card className={industry.is_active ? "tw:border-[var(--zella-danger-border)]" : ""}>
            <CardHeader><H2>{industry.is_active ? `Stop offering ${industry.name}` : `Offer ${industry.name} again`}</H2>
              <CardDescription>{industry.is_active ? "New businesses can't choose it. Businesses already in it keep working." : "New businesses can choose it again, as its launch status allows."} Recorded in Audit logs.</CardDescription></CardHeader>
            <CardContent><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={busy} onClick={onActive}>{industry.is_active ? "Stop offering" : "Offer again"}</Button></CardContent>
          </Card>
        )}
      </div>
    </div>
  );
}

// ---------- Words ----------
function Words({ industry, draft, setDraft, industryData }) {
  const t = draft.terminology;
  const setTerm = (k, v) => setDraft({ ...draft, terminology: { ...t, [k]: v } });
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Card>
        <CardHeader><H2>About {industry.name}</H2></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ind-desc">Description</Label>
            <Input id="ind-desc" value={draft.description} placeholder="What kind of businesses this covers" onChange={(e) => setDraft({ ...draft, description: e.target.value })} className="tw:min-h-[var(--zella-tap-min)]" /></div>
          {industryData && (
            <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ind-booking">How businesses book</Label>
              <NativeSelect id="ind-booking" value={draft.bookingModel} onChange={(e) => setDraft({ ...draft, bookingModel: e.target.value })}>
                <NativeSelectOption value="">Not set</NativeSelectOption>
                {Object.entries(BOOKING_WORDS).map(([k, l]) => <NativeSelectOption key={k} value={k}>{l}</NativeSelectOption>)}
              </NativeSelect></div>
          )}
        </CardContent>
      </Card>
      <Card>
        <CardHeader><H2>Words</H2><CardDescription>What a {industry.name} business calls things in its CRM and on calls. An empty box falls back to the general word.</CardDescription></CardHeader>
        <CardContent className="tw:overflow-x-auto">
          <Table>
            <TableHeader><TableRow><TableHead>Thing</TableHead><TableHead>One</TableHead><TableHead>Many</TableHead></TableRow></TableHeader>
            <TableBody>{TERM_ROWS.map(([one, many, label]) => (
              <TableRow key={one}><TableCell className="tw:font-medium">{label}</TableCell>
                <TableCell><Input aria-label={`${label}, one`} value={t[one] ?? ""} onChange={(e) => setTerm(one, e.target.value)} className="tw:min-h-[var(--zella-tap-min)] tw:min-w-36" /></TableCell>
                <TableCell><Input aria-label={`${label}, many`} value={t[many] ?? ""} onChange={(e) => setTerm(many, e.target.value)} className="tw:min-h-[var(--zella-tap-min)] tw:min-w-36" /></TableCell></TableRow>
            ))}</TableBody>
          </Table>
        </CardContent>
      </Card>
    </div>
  );
}

// ---------- AI receptionist ----------
function Receptionist({ industry, draft, setDraft, owner }) {
  const voice = draft.terminology.voice ?? {};
  const setVoice = (k, v) => setDraft({ ...draft, terminology: { ...draft.terminology, voice: { ...voice, [k]: v } } });
  return (
    <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-2">
      <Card>
        <CardHeader><H2>How the AI receptionist talks</H2><CardDescription>What a new {industry.name} business's AI receptionist starts with. Each business can change its own greeting.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ai-greeting">Greeting</Label>
            <Textarea id="ai-greeting" rows={3} value={voice.greeting ?? ""} placeholder="Thank you for calling. How can I help you today?" onChange={(e) => setVoice("greeting", e.target.value)} /></div>
          {VOICE_FIELDS.map(([k, l, ph]) => (
            <div key={k} className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor={`ai-${k}`}>{l}</Label>
              <Input id={`ai-${k}`} value={voice[k] ?? ""} placeholder={`For example ${ph}`} onChange={(e) => setVoice(k, e.target.value)} className="tw:min-h-[var(--zella-tap-min)]" /></div>
          ))}
        </CardContent>
      </Card>
      <SafetyLines industry={industry} owner={owner} />
    </div>
  );
}

// ---------- Modules ----------
function Modules({ industry, draft, setDraft, usage }) {
  const setModule = (i, m) => setDraft({ ...draft, modules: draft.modules.map((x, j) => (j === i ? m : x)) });
  // a module's name and description show as text; Rename opens them (a new module opens at once)
  const [renaming, setRenaming] = useState(() => new Set());
  const on = draft.modules.filter((m) => m.isActive).length;
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:border-b tw:py-4"><H2>Modules</H2>
        <CardDescription>What {industry.name} businesses can use: {on} of {draft.modules.length} offered. Switching one off removes it at once from every {industry.name} business that has it on; their data is kept, and switching it back on gives it back.</CardDescription></CardHeader>
      <ul className="tw:m-0 tw:list-none tw:divide-y tw:p-0">
        {draft.modules.map((m, i) => {
          const n = m.id && usage ? usage[m.id] ?? 0 : null;
          return (
            <li key={m.id || `new-${i}`} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-3">
              {!m.id || renaming.has(m.id) ? (
                <div className="tw:flex tw:min-w-0 tw:flex-1 tw:basis-64 tw:flex-col tw:gap-1">
                  <Input aria-label="Module name" value={m.name} placeholder="Module name" onChange={(e) => setModule(i, { ...m, name: e.target.value })} className="tw:min-h-[var(--zella-tap-min)] tw:font-medium" />
                  <Input aria-label="Module description" value={m.description} placeholder="Short description (optional)" onChange={(e) => setModule(i, { ...m, description: e.target.value })} className="tw:min-h-[var(--zella-tap-min)]" />
                </div>
              ) : (
                <div className="tw:flex tw:min-w-0 tw:flex-1 tw:basis-64 tw:items-center tw:gap-2">
                  <div className="tw:min-w-0"><div className="tw:font-medium">{m.name}</div><div className="tw:text-sm tw:text-muted-foreground">{m.description || "No description"}</div></div>
                  <Button variant="ghost" size="sm" className="tw:min-h-[var(--zella-tap-min)]" aria-label={`Rename ${m.name}`} onClick={() => setRenaming((x) => new Set(x).add(m.id))}>Rename</Button>
                </div>
              )}
              <span className="tw:w-44 tw:text-sm tw:text-muted-foreground">
                {!m.id ? "New" : usage === undefined ? "Couldn't count businesses" : usage === null ? "Counting businesses" : n ? `On for ${businessWord(n)}` : "No business has it on"}
              </span>
              {m.id ? <Switch aria-label={`Offer ${m.name || "module"}`} checked={m.isActive} onCheckedChange={(v) => setModule(i, { ...m, isActive: v })} />
                : <Button variant="ghost" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => setDraft({ ...draft, modules: draft.modules.filter((_, j) => j !== i) })}>Remove</Button>}
            </li>
          );
        })}
      </ul>
      <div className="tw:border-t tw:px-6 tw:py-3">
        <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => setDraft({ ...draft, modules: [...draft.modules, { name: "", description: "", isActive: true }] })}><Icon name="add" size="sm" /> Add module</Button>
      </div>
    </Card>
  );
}

// ---------- Automations ----------
function Automations({ industry, draft, setDraft, industryData }) {
  if (!industryData) return <Card><CardContent className="tw:py-6 tw:text-sm">The starting automations need the industry data update on the server.</CardContent></Card>;
  const set = draft.automationDefaults ?? emptyAutomations();
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:border-b tw:py-4"><H2>Starting automations</H2>
        <CardDescription>Which automations a new {industry.name} business starts with. Each business can still change its own.{draft.automationDefaults ? "" : " Not set for this industry, so it uses the standard set."}</CardDescription></CardHeader>
      <ul className="tw:m-0 tw:list-none tw:divide-y tw:p-0">
        {CATALOG.map(([type, title]) => {
          const on = Boolean(set[type]?.enabled);
          const label = cap(title("appointment"));
          return (
            <li key={type} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-3 tw:px-6 tw:py-2">
              <span>{label}</span>
              <Switch aria-label={`Start new businesses with ${title("appointment")}`} checked={on}
                onCheckedChange={(v) => { const next = structuredClone(set); next[type] = { enabled: v, settings: next[type]?.settings ?? {} }; setDraft({ ...draft, automationDefaults: next }); }} />
            </li>
          );
        })}
      </ul>
    </Card>
  );
}

// ---------- Activity: this industry's changes from Audit logs ----------
function Activity({ industry }) {
  const [st, setSt] = useState({ loading: true });
  useEffect(() => {
    let live = true;
    callOwnerFunction("audit_logs", { entityType: "industry", entityId: industry.id })
      .then((d) => live && setSt({ rows: Array.isArray(d?.logs) ? d.logs : null }))
      .catch((e) => live && setSt({ error: e?.status === 403 ? "Activity needs the Audit logs permission." : friendlyError(e) }));
    return () => { live = false; };
  }, [industry.id]);
  return (
    <Card>
      <CardHeader><H2>Activity</H2><CardDescription>What changed in {industry.name} and who did it, newest first. Everything is in Audit logs.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
        {st.loading ? <p className="tw:m-0 tw:text-muted-foreground">Loading</p>
          : st.error ? <p className="tw:m-0 tw:text-muted-foreground">{st.error}</p>
          : !st.rows ? <p className="tw:m-0 tw:text-muted-foreground">Activity couldn't be read just now.</p>
          : st.rows.length === 0 ? <p className="tw:m-0 tw:text-muted-foreground">Nothing has changed yet.</p>
          : st.rows.map((r) => (
            <div key={r.id} className="tw:flex tw:flex-col tw:gap-x-4 tw:py-2 tw:first:pt-0 tw:sm:flex-row">
              <span className="tw:text-muted-foreground tw:sm:w-44 tw:sm:shrink-0">{formatDateTime(r.created_at)}</span>
              <span className="tw:min-w-0 tw:sm:flex-1">{cap(String(r.action ?? "").split(".").slice(1).join(" ").replace(/_/g, " ").replace(/^crm\b/, "CRM")) || "A change"}</span>
              <span className="tw:text-muted-foreground tw:[overflow-wrap:anywhere]">{r.actor?.email ?? r.actor ?? (r.user_id ? "An admin" : "Zella Voice")}</span>
            </div>
          ))}
      </CardContent>
    </Card>
  );
}

export function IndustryDetail({ industry, tab, industryData, owner, canConfigure, onReload, onPatch, onUnsaved, onOpenBusinesses }) {
  const [draft, setDraftState] = useState(() => toDraft(industry));
  const [base, setBase] = useState(industry);
  const [identityDirty, setIdentityDirty] = useState(false);
  const [usage, setUsage] = useState(null);   // module id -> businesses; null counting, undefined failed
  const [usageTick, setUsageTick] = useState(0);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [confirm, setConfirm] = useState(null);
  // a fresh list answer for this industry while nothing is unsaved starts the draft from it (render time, not an effect)
  const dirty = draftChanged(base, draft);
  if (industry !== base && !dirty) { setBase(industry); setDraftState(toDraft(industry)); }
  useEffect(() => { onUnsaved(dirty || identityDirty); return () => onUnsaved(false); }, [dirty, identityDirty, onUnsaved]);

  useEffect(() => {
    let live = true;
    callOwnerFunction("industry_module_usage", { industryId: industry.id })
      .then((d) => live && setUsage(d?.modules && typeof d.modules === "object" && !Array.isArray(d.modules) ? d.modules : undefined))
      .catch(() => live && setUsage(undefined));
    return () => { live = false; };
  }, [industry.id, usageTick]);

  const send = async (confirmOff, reason) => {
    setSaving(true);
    try {
      await callOwnerFunction("industry_save", {
        industryId: industry.id, description: draft.description, terminology: draft.terminology, modules: draft.modules, confirmOff, reason,
        ...(industryData ? { bookingModel: draft.bookingModel || null, automationDefaults: draft.automationDefaults } : {}),
      });
      setNotice(`${industry.name} saved.`);
      setBase(null);   // the next list answer starts the draft afresh
      setUsageTick((t) => t + 1);
      await onReload();
    } finally { setSaving(false); }
  };
  const save = () => {
    setError(""); setNotice("");
    const off = switchesOff(industry.modules, draft.modules);
    if (off && usage === undefined) return setError("Couldn't count the businesses using these modules. Reload the page before switching one off.");
    if (off && usage === null) return setError("Still counting the businesses using these modules. Try again in a moment.");
    const losing = modulesLosingUsers(industry.modules, draft.modules, usage);
    if (losing.length) return setConfirm({ kind: "modules", losing });
    return send([], "").catch((err) => {
      if (err?.status === 409) { setUsageTick((t) => t + 1); return setError("Some businesses have started using a module you are switching off. Save again to see who loses it."); }
      return setError(friendlyError(err));
    });
  };
  const setDraft = (d) => { setNotice(""); setDraftState(d); };
  const blockedByDraft = dirty ? "Save or discard your changes first." : "";
  const editable = ["words", "ai", "modules", "automations"].includes(tab);

  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <Head industry={industry} owner={owner} onLaunch={() => setConfirm({ kind: "launch" })} />
      <Tabs industry={industry} tab={tab} />
      {notice && <p role="status" className="tw:m-0 tw:text-sm">{notice}</p>}
      {error && <Alert variant="destructive"><Icon name="error" size="sm" /><AlertTitle>Not saved</AlertTitle><AlertDescription>{error}</AlertDescription></Alert>}
      {tab === "overview" && <Overview industry={industry} owner={owner} canConfigure={canConfigure} onOpenBusinesses={onOpenBusinesses} busy={saving || Boolean(blockedByDraft)}
        onSensitive={() => setConfirm({ kind: "sensitive", sensitive: !industry.sensitive })} onActive={() => setConfirm({ kind: "active", active: !industry.is_active })} />}
      {tab === "crm" && <IndustryCrm industry={industry} canConfigure={canConfigure} onReload={onReload} onNotice={setNotice} />}
      {tab === "words" && <Words industry={industry} draft={draft} setDraft={setDraft} industryData={industryData} />}
      {tab === "ai" && <Receptionist industry={industry} draft={draft} setDraft={setDraft} owner={owner} />}
      {tab === "modules" && <Modules industry={industry} draft={draft} setDraft={setDraft} usage={usage} />}
      {tab === "automations" && <Automations industry={industry} draft={draft} setDraft={setDraft} industryData={industryData} />}
      {tab === "records" && <Card><CardContent className="tw:py-4"><IndustryRecords key={industry.id} industryId={industry.id} industryName={industry.name} /></CardContent></Card>}
      {tab === "look" && <Card><CardContent className="tw:py-4">
        <IdentityEditor key={`identity-${industry.id}`} industry={industry} onDirtyChange={setIdentityDirty} canEdit={canConfigure}
          onSaved={(identity) => onPatch({ identity })} /></CardContent></Card>}
      {tab === "activity" && <Activity industry={industry} />}
      {(editable || dirty) && <SaveBar dirty={dirty} saving={saving} canSave={canConfigure} onDiscard={() => setDraftState(toDraft(industry))} onSave={save} />}

      {confirm?.kind === "modules" && (
        <ReasonConfirm title="Switch modules off for every business?" icon="toggle_off" danger confirmLabel="Switch off and save"
          onClose={() => setConfirm(null)} onConfirm={(reason) => send(confirm.losing.map((m) => m.id), reason)}>
          <p>Saving removes these modules at once from the businesses in {industry.name} that have them on:</p>
          <ul>{confirm.losing.map((m) => <li key={m.id}><strong>{businessWord(m.businesses)}</strong> lose {m.name}</li>)}</ul>
          <p>Their data stays. Switching a module back on gives it back to them.</p>
        </ReasonConfirm>
      )}
      {confirm?.kind === "sensitive" && (
        <ReasonConfirm title={confirm.sensitive ? `Make ${industry.name} sensitive?` : `Turn off sensitive for ${industry.name}?`} icon={confirm.sensitive ? "lock" : "lock_open"}
          danger={!confirm.sensitive} word={confirm.sensitive ? undefined : "TURN OFF"} confirmLabel={confirm.sensitive ? "Make sensitive" : "Turn off"}
          onClose={() => setConfirm(null)}
          onConfirm={async (reason) => {
            const d = await callOwnerFunction("industry_set_sensitive", { industryId: industry.id, sensitive: confirm.sensitive, reason, confirm: true });
            setNotice(`${d.name} is ${confirm.sensitive ? "sensitive: staff never see call transcripts" : "no longer sensitive: staff may see call transcripts where the owner allows"}.`);
            await onReload();
          }}>
          {confirm.sensitive ? <p>Staff in the {businessWord(industry.businessCount)} in {industry.name} will no longer see call transcripts.</p>
            : <p>Staff in the {businessWord(industry.businessCount)} in {industry.name} may then read call transcripts, where each owner allows it. Only do this after checking the industry handles no private health, legal or financial details.</p>}
        </ReasonConfirm>
      )}
      {confirm?.kind === "active" && (
        <ReasonConfirm title={confirm.active ? `Offer ${industry.name} again?` : `Stop offering ${industry.name}?`} icon={confirm.active ? "toggle_on" : "toggle_off"}
          danger={!confirm.active} confirmLabel={confirm.active ? "Offer again" : "Stop offering"} onClose={() => setConfirm(null)}
          onConfirm={async (reason) => {
            const d = await callOwnerFunction("industry_set_active", { industryId: industry.id, active: confirm.active, reason });
            setNotice(`${d.name} is ${confirm.active ? "offered again for new businesses" : "no longer offered for new businesses"}.`);
            await onReload();
          }}>
          {confirm.active ? <p>{industry.name} will be offered again when a business is created, as its launch status allows.</p>
            : <p>{industry.name} won't be offered when a business is created. The {businessWord(industry.businessCount)} already in it keep working as they are, with their modules and words.</p>}
        </ReasonConfirm>
      )}
      {confirm?.kind === "launch" && (
        <LaunchDialog industry={industry} onClose={() => setConfirm(null)}
          onDone={async (state) => { setConfirm(null); setNotice(`${industry.name} is now ${launchWords(state).word.toLowerCase()}.`); await onReload(); }} />
      )}
    </section>
  );
}
