// The admin dashboard's Help assistant page (D-346, owner 21 Dec 2026: "admin dashboard can control that bot knowledge
// and everything from admin dashboard"; mock-ups approved the same day, web/src/dev/KitHelpAssistant.jsx;
// ARCHITECTURE §10.22.12). Three tabs:
//   Knowledge  the help library: topics, status, search, New article; one article's editor (a draft beside the
//              published words, a preview, Publish and Archive for a Zella Voice owner with a confirmation, the version
//              history with Restore into the draft)
//   Behavior   the greeting, the quick questions, the wait, when the team is called, the limits and the model (from
//              the platform's approved list; a Zella Voice owner changes it); the protected rules, always on
//   Test       one question against the published articles, or with the drafts: the answer and the articles used
//              (one real AI call; nothing is sent to a business and the test is not kept as a chat)
// Every call is checked again on the server (support.manage; an owner for publish, archive and the model).
import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { AUDIENCE_KEYS, CRITICAL, DEFAULT_PROTECTED, LOCKED, TABS, TEST_SOURCES, TEST_STEPS, TOPIC_KEYS, addChip, articleChip, articleProblem,
  articleStateChip, audienceWords, canArchive, canPublish, canRestore, countChips, editorDirty, editorForm, editorHeading, errorWords, removeChip,
  settingsChanges, settingsDirty, settingsErrors, settingsForm, firstInvalidField, PHONE_HIDDEN, articleSubline, slugFrom, testProblem, testResult, topicFilters, topicWords, versionBy, versionWords, whenWords } from "./helpAssistant.js";
import * as api from "./helpAssistantApi.js";
import { addLeaveGuard, confirmLeave } from "../../router";
import LiveChat from "../supportChat/LiveChat";
import { helpTabOf, routeTabChange } from "./helpAssistantNav.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

function Problem({ text, onRetry }) {
  if (!text) return null;
  return (
    <Alert variant="destructive" role="alert">
      <Icon name="error" size="sm" />
      <AlertTitle>{text}</AlertTitle>
      {onRetry ? <AlertDescription><Button variant="outline" size="sm" className={TAP} onClick={onRetry}>Try again</Button></AlertDescription> : null}
    </Alert>
  );
}

function Bubble({ label, children }) {
  return (
    <div className="tw:flex tw:gap-2">
      <span aria-hidden="true" className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"><Icon name="smart_toy" size="sm" /></span>
      <div className="tw:grid tw:min-w-0 tw:gap-1">
        <span className="tw:text-xs tw:text-muted-foreground">{label}</span>
        <div className="tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">{children}</div>
      </div>
    </div>
  );
}

// ---- Knowledge: the list -----------------------------------------------------------------------------------------
function KnowledgeList({ onOpen, onNew }) {
  const [state, setState] = useState({ loading: true, rows: [], counts: null, error: null });
  const [topic, setTopic] = useState("");
  const [status, setStatus] = useState("all");
  const [search, setSearch] = useState("");
  const req = useRef(0);
  const load = useCallback(async () => {
    const mine = ++req.current;
    setState((s) => ({ ...s, loading: true, error: null }));
    try {
      const data = await api.listArticles(status, null, search.trim() || null);
      if (mine === req.current) setState({ loading: false, rows: data?.rows ?? [], counts: data?.counts ?? null, error: null });
    } catch (e) {
      if (mine === req.current) setState({ loading: false, rows: [], counts: null, error: errorWords(e) });
    }
  }, [status, search]);
  useEffect(() => { const t = setTimeout(load, search ? 300 : 0); return () => clearTimeout(t); }, [load, search]);
  const shown = topic ? state.rows.filter((r) => r.topic === topic) : state.rows;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div role="group" aria-label="Topic" className="tw:flex tw:flex-wrap tw:gap-2">
          {topicFilters(state.rows).map(([key, text, n]) => (
            <Button key={key || "all"} variant={topic === key ? "secondary" : "ghost"} size="sm" className={TAP} aria-pressed={topic === key} onClick={() => setTopic(key)}>
              {text} <span className="tw:text-xs tw:text-muted-foreground">{n}</span>
            </Button>
          ))}
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <NativeSelect aria-label="Status" value={status} onChange={(e) => setStatus(e.target.value)} className="tw:h-11">
            <NativeSelectOption value="all">All statuses</NativeSelectOption>
            <NativeSelectOption value="published">Published</NativeSelectOption>
            <NativeSelectOption value="draft">Drafts</NativeSelectOption>
            <NativeSelectOption value="archived">Archived</NativeSelectOption>
          </NativeSelect>
          <Input aria-label="Search articles" placeholder="Search articles" value={search} onChange={(e) => setSearch(e.target.value)} className="tw:h-11 tw:w-[220px]" />
          <Button className={TAP} onClick={onNew}><Icon name="add" size="sm" />New article</Button>
        </div>
      </div>
      <div className="tw:flex tw:flex-wrap tw:gap-2">{countChips(state.counts).map((c) => <StatusBadge key={c.text} tone={c.tone}>{c.text}</StatusBadge>)}</div>
      <Problem text={state.error} onRetry={load} />
      {state.loading && !state.rows.length ? (
        <div className="tw:grid tw:gap-2" aria-busy="true" aria-label="Loading articles">{[0, 1, 2, 3].map((i) => <Skeleton key={i} className="tw:h-11" />)}</div>
      ) : !state.error && !shown.length ? (
        <Card><CardContent className="tw:py-6 tw:text-center tw:text-muted-foreground">{search || topic || status !== "all" ? "No articles match. Change the filters." : "No articles yet. Add the first one."}</CardContent></Card>
      ) : shown.length ? (
        <Card className="tw:py-0"><CardContent className="tw:overflow-x-auto tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Article</TableHead><TableHead className={PHONE_HIDDEN}>Topic</TableHead><TableHead className={PHONE_HIDDEN}>Who sees it</TableHead><TableHead>Status</TableHead><TableHead className={PHONE_HIDDEN}>Updated</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>{shown.map((r) => {
              const chip = articleChip(r);
              return (
                <TableRow key={r.id}>
                  <TableCell className="tw:font-medium tw:whitespace-normal">{r.draft_title && r.status !== "published" ? r.draft_title : r.title ?? r.draft_title}
                    <span className="tw:block tw:text-xs tw:font-normal tw:text-muted-foreground tw:sm:hidden">{articleSubline(r)}</span></TableCell>
                  <TableCell className={PHONE_HIDDEN}>{topicWords(r.topic)}</TableCell><TableCell className={`${PHONE_HIDDEN} tw:text-sm`}>{audienceWords(r.audience)}</TableCell>
                  <TableCell><StatusBadge tone={chip.tone}>{chip.text}</StatusBadge></TableCell>
                  <TableCell className={`${PHONE_HIDDEN} tw:text-sm tw:text-muted-foreground`}>{whenWords(r.updated_at)}</TableCell>
                  <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP} onClick={() => onOpen(r.id)}>Open</Button></TableCell>
                </TableRow>
              );
            })}</TableBody>
          </Table>
        </CardContent></Card>
      ) : null}
    </div>
  );
}

// ---- Knowledge: one article ----------------------------------------------------------------------------------------
function ArticleEditor({ id, onBack, onSaved, focusHeading = true }) {
  const isNew = !id;
  const [data, setData] = useState(null);            // { article, versions, can_publish }
  const [loadError, setLoadError] = useState(null);
  const [form, setForm] = useState(editorForm(null));
  const [busy, setBusy] = useState("");
  const [problem, setProblem] = useState(null);
  const [notice, setNotice] = useState(null);
  const [confirm, setConfirm] = useState(null);       // "publish" | "archive" | { kind: "restore", version }
  const headRef = useRef(null);
  const load = useCallback(async () => {
    if (isNew) return;
    setLoadError(null);
    try { const d = await api.getArticle(id); setData(d); setForm(editorForm(d?.article)); } catch (e) { setLoadError(errorWords(e)); }
  }, [id, isNew]);
  useEffect(() => { load(); }, [load]);
  // opened from the list: the heading takes focus, so a screen reader starts at the article (as the sign-up panels do)
  useEffect(() => { if (focusHeading) headRef.current?.focus({ preventScroll: true }); }, [data?.article?.id, focusHeading]);
  const article = data?.article ?? null, owner = Boolean(data?.can_publish);
  const head = editorHeading(article);
  const set = (k) => (e) => { setForm((f) => ({ ...f, [k]: e.target.value })); setNotice(null); };
  const act = async (what, fn, done) => {
    setBusy(what); setProblem(null); setNotice(null);
    try { const d = await fn(); setData(d); setForm(editorForm(d?.article)); setNotice(done); onSaved?.(d?.article?.id); }
    catch (e) { setProblem(errorWords(e)); }
    finally { setBusy(""); setConfirm(null); }
  };
  const save = () => {
    const p = articleProblem(form, !article);
    if (p) { setProblem(p); return; }
    act("save", () => api.saveArticle({ id: article?.id ?? null, slug: article ? null : slugFrom(form.title), topic: form.topic, audience: form.audience,
      title: form.title.trim(), body: form.body.trim(), sourceNote: form.sourceNote }), "Draft saved. The assistant still uses the published words.");
  };
  const dirty = editorDirty(article, form);
  // Restore replaces the form and the server draft: with unsaved words it asks first (CodeAnt on #931)
  const restore = (v) => act("restore", () => api.restoreArticle(article.id, v.id), "Restored into the draft. Check it, then publish.");
  // unsaved words are protected like other forms: Back, the page tabs and every navigation ask first (router.js)
  const dirtyRef = useRef(false);
  dirtyRef.current = dirty;
  useEffect(() => addLeaveGuard(() => dirtyRef.current), []);
  if (loadError) return <div className="tw:grid tw:gap-4"><Back onBack={onBack} /><Problem text={loadError} onRetry={load} /></div>;
  if (!isNew && !data) return <div className="tw:grid tw:gap-3" aria-busy="true" aria-label="Loading the article"><Back onBack={onBack} /><Skeleton className="tw:h-64" /></div>;
  const preview = form.body.trim();
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Back onBack={onBack} />
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_22rem]">
        <div className="tw:grid tw:gap-4">
          <Card>
            <CardHeader>
              <CardTitle><h2 ref={headRef} tabIndex={-1} data-panel-heading className="tw:m-0 tw:text-lg tw:font-semibold tw:outline-none">{head.title}</h2></CardTitle>
              <CardDescription>{head.note}</CardDescription>
              <CardAction className="tw:flex tw:flex-wrap tw:gap-1">{head.chips.map((c) => <StatusBadge key={c.text} tone={c.tone}>{c.text}</StatusBadge>)}</CardAction>
            </CardHeader>
            <CardContent className="tw:grid tw:gap-4">
              <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
                <Field><FieldLabel htmlFor="ha-topic">Topic</FieldLabel>
                  <NativeSelect id="ha-topic" value={form.topic} onChange={set("topic")} className="tw:h-11">
                    <NativeSelectOption value="">Pick a topic</NativeSelectOption>
                    {[...new Set([...TOPIC_KEYS, ...(form.topic ? [form.topic] : [])])].map((t) => <NativeSelectOption key={t} value={t}>{topicWords(t)}</NativeSelectOption>)}
                  </NativeSelect></Field>
                <Field><FieldLabel htmlFor="ha-audience">Who sees it</FieldLabel>
                  <NativeSelect id="ha-audience" value={form.audience} onChange={set("audience")} className="tw:h-11">
                    {AUDIENCE_KEYS.map((a) => <NativeSelectOption key={a} value={a}>{audienceWords(a)}</NativeSelectOption>)}
                  </NativeSelect></Field>
              </div>
              <Field><FieldLabel htmlFor="ha-title">Title</FieldLabel><Input id="ha-title" value={form.title} maxLength={120} onChange={set("title")} className="tw:h-11" /></Field>
              <Field>
                <FieldLabel htmlFor="ha-body">Words the assistant reads</FieldLabel>
                <Textarea id="ha-body" rows={10} value={form.body} maxLength={20000} onChange={set("body")} />
                <FieldDescription>Public facts for businesses only. Never a price, a key, another business or anything internal: the page refuses card numbers and keys.</FieldDescription>
              </Field>
              <Problem text={problem} />
              {notice ? <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{notice}</p> : null}
            </CardContent>
            <CardFooter className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2">
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                <Button variant="outline" className={TAP} disabled={Boolean(busy) || (!dirty && Boolean(article))} onClick={save}>{busy === "save" ? "Saving" : "Save draft"}</Button>
                {canArchive(article, owner) ? <Button variant="ghost" className={TAP} disabled={Boolean(busy)} onClick={() => setConfirm("archive")}>Archive</Button> : null}
              </div>
              {article ? (
                canPublish(article, owner)
                  ? <Button className={TAP} disabled={Boolean(busy) || dirty} onClick={() => setConfirm("publish")}><Icon name="publish" size="sm" />Publish</Button>
                  : !owner && (article.has_draft || article.status === "draft") ? <span className="tw:text-sm tw:text-muted-foreground">A Zella Voice owner publishes drafts.</span> : null
              ) : null}
            </CardFooter>
          </Card>
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Preview</CardTitle><CardDescription>The words the assistant would read for a question on this topic.</CardDescription></CardHeader>
            <CardContent>{preview ? <Bubble label="What the assistant reads">{preview}</Bubble> : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Write the words to see them here.</p>}</CardContent>
          </Card>
        </div>
        <div className="tw:grid tw:gap-4">
          <Alert><Icon name="verified_user" size="sm" /><AlertTitle>Publish with care</AlertTitle><AlertDescription>Only a Zella Voice owner publishes. Publishing asks once more and is logged; the assistant uses the new words from the next question.</AlertDescription></Alert>
          {article ? (
            <Card className="tw:gap-3">
              <CardHeader><CardTitle>Versions</CardTitle><CardDescription>Every change, who made it and when.</CardDescription></CardHeader>
              <CardContent className="tw:grid tw:gap-3 tw:text-sm">
                {(data?.versions ?? []).length ? data.versions.map((v) => (
                  <div key={v.id} className="tw:flex tw:items-center tw:justify-between tw:gap-2">
                    <div className="tw:grid"><span className="tw:font-medium">{versionWords(v)}</span><span className="tw:text-xs tw:text-muted-foreground">{versionBy(v)}, {whenWords(v.at)}</span></div>
                    {canRestore(v) ? <Button variant="ghost" size="sm" className={TAP} disabled={Boolean(busy)}
                      onClick={() => { if (dirty) { setConfirm({ kind: "restore", version: v }); return; } restore(v); }}>Restore</Button> : null}
                  </div>
                )) : <span className="tw:text-muted-foreground">No changes yet.</span>}
              </CardContent>
            </Card>
          ) : null}
        </div>
      </div>
      <AlertDialog open={Boolean(confirm)} onOpenChange={(o) => { if (!o) setConfirm(null); }}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>{confirm?.kind === "restore" ? "Restore this version?" : confirm === "archive" ? "Archive this article?" : "Publish this draft?"}</AlertDialogTitle>
            <AlertDialogDescription>{confirm?.kind === "restore"
              ? "You have unsaved changes. Restoring this version replaces them."
              : confirm === "archive"
              ? "The assistant stops using it from the next question. You can bring it back by saving a draft and publishing it."
              : `Version ${(article?.version ?? 0) + 1} replaces ${article?.version ? `version ${article.version}` : "nothing"} for every business in the Help chat.`}</AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel className={TAP}>{confirm?.kind === "restore" ? "Keep editing" : "Cancel"}</AlertDialogCancel>
            <AlertDialogAction className={TAP} disabled={Boolean(busy)} onClick={(e) => {
              e.preventDefault();
              if (confirm?.kind === "restore") restore(confirm.version);
              else if (confirm === "archive") act("archive", () => api.archiveArticle(article.id), "Archived. The assistant no longer uses it.");
              else act("publish", () => api.publishArticle(article.id), "Published. The assistant uses it from the next question.");
            }}>{confirm?.kind === "restore" ? "Restore" : confirm === "archive" ? "Archive" : `Publish version ${(article?.version ?? 0) + 1}`}</AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
}
const Back = ({ onBack }) => <Button variant="ghost" className={`${TAP} tw:w-fit`} onClick={onBack}><Icon name="arrow_back" size="sm" />All articles</Button>;

// ---- Behavior ------------------------------------------------------------------------------------------------------
function ToggleRow({ id, title, text, checked, onChange, locked, disabled }) {
  // the whole row is the switch's label, so the target is the row (at least 44px), not the small switch alone
  return (
    <div className={`${TAP} tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-2`}>
      <label htmlFor={id} className="tw:grid tw:flex-1 tw:cursor-pointer"><span className="tw:font-medium">{title}</span><span className="tw:text-sm tw:text-muted-foreground">{text}</span></label>
      {locked ? <StatusBadge tone="neutral"><Icon name="lock" size="sm" />Always on</StatusBadge>
        : <span className={`${TAP} tw:inline-flex tw:min-w-[var(--zella-tap-min)] tw:items-center tw:justify-center`}><Switch id={id} checked={checked} onCheckedChange={onChange} disabled={disabled} /></span>}
    </div>
  );
}

function Behavior() {
  const [saved, setSaved] = useState(null);
  const [form, setForm] = useState(null);
  const [loadError, setLoadError] = useState(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState(null);
  const [notice, setNotice] = useState(null);
  const [chip, setChip] = useState("");
  const [errors, setErrors] = useState({});
  const load = useCallback(async () => {
    setLoadError(null);
    try { const s = await api.getSettings(); setSaved(s); setForm(settingsForm(s)); } catch (e) { setLoadError(errorWords(e)); }
  }, []);
  useEffect(() => { load(); }, [load]);
  // unsaved settings are protected like the article editor: the tabs, Back and every navigation ask first (CodeAnt on #931)
  const dirtyRef = useRef(false);
  dirtyRef.current = settingsDirty(saved, form);
  useEffect(() => addLeaveGuard(() => dirtyRef.current), []);
  if (loadError) return <Problem text={loadError} onRetry={load} />;
  if (!form) return <div className="tw:grid tw:gap-3" aria-busy="true" aria-label="Loading the settings"><Skeleton className="tw:h-40" /><Skeleton className="tw:h-40" /></div>;
  const owner = Boolean(saved?.can_publish);
  const models = Array.isArray(saved?.models) ? saved.models : [];
  const changes = settingsChanges(saved, form);
  const set = (k, v) => { setForm((f) => ({ ...f, [k]: v })); setNotice(null); setProblem(null); setErrors((e) => (e[k] ? { ...e, [k]: undefined } : e)); };
  const showErrors = (e) => { setErrors(e); const id = firstInvalidField(e); if (id) requestAnimationFrame(() => document.getElementById(id)?.focus()); };
  // a field's own error, linked to it by aria-describedby (#931)
  const bad = (k, id) => (errors[k] ? { "aria-invalid": true, "aria-describedby": `${id}-error` } : {});
  const fieldError = (id, k) => (errors[k] ? <p id={`${id}-error`} role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{errors[k]}</p> : null);
  const save = async () => {
    const e = settingsErrors(form);
    if (Object.keys(e).length) { showErrors(e); return; }
    setErrors({}); setBusy(true); setProblem(null);
    try { const s = await api.saveSettings(changes); setSaved(s); setForm(settingsForm(s)); setNotice("Saved. The Help chat uses the new settings from the next message."); }
    catch (e) { setProblem(errorWords(e)); }
    finally { setBusy(false); }
  };
  const add = () => { const r = addChip(form.chips, chip); if (r.problem) { showErrors({ ...errors, chips: r.problem }); return; } set("chips", r.list); setChip(""); };
  const protectedRules = Array.isArray(saved?.protected) && saved.protected.length ? saved.protected : DEFAULT_PROTECTED;
  return (
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_24rem]">
      <div className="tw:grid tw:gap-4">
        <Card>
          <CardHeader><CardTitle>What the business sees first</CardTitle></CardHeader>
          <CardContent className="tw:grid tw:gap-4">
            <Field><FieldLabel htmlFor="ha-greeting">Greeting</FieldLabel><Input id="ha-greeting" className="tw:h-11" maxLength={300} value={form.greeting} onChange={(e) => set("greeting", e.target.value)} {...bad("greeting", "ha-greeting")} />
              {fieldError("ha-greeting", "greeting")}
              <FieldDescription>The "AI" label is added on every message and can't be removed.</FieldDescription></Field>
            <Field>
              <FieldLabel htmlFor="ha-chip">Quick questions (up to 6)</FieldLabel>
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                {form.chips.map((c) => (
                  <span key={c} className="tw:flex tw:items-center tw:gap-1 tw:rounded-full tw:border tw:border-border tw:pl-3 tw:text-sm">{c}
                    <button type="button" aria-label={`Remove ${c}`} onClick={() => set("chips", removeChip(form.chips, c))}
                      className={`${TAP} tw:inline-flex tw:min-w-[var(--zella-tap-min)] tw:items-center tw:justify-center tw:rounded-full`}><Icon name="close" size="sm" /></button></span>
                ))}
              </div>
              {form.chips.length < 6 ? (
                <div className="tw:flex tw:flex-wrap tw:gap-2">
                  <Input id="ha-chip" className="tw:h-11 tw:max-w-sm" maxLength={60} placeholder="Add a quick question" value={chip} onChange={(e) => setChip(e.target.value)}
                    onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); add(); } }} {...bad("chips", "ha-chip")} />
                  <Button variant="outline" className={TAP} onClick={add}><Icon name="add" size="sm" />Add</Button>
                </div>
              ) : null}
              {fieldError("ha-chip", "chips")}
            </Field>
            <Field><FieldLabel htmlFor="ha-wait">Wait shown when the team is called</FieldLabel><Input id="ha-wait" className="tw:h-11" maxLength={120} value={form.wait_text} onChange={(e) => set("wait_text", e.target.value)} {...bad("wait_text", "ha-wait")} />
              {fieldError("ha-wait", "wait_text")}</Field>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>When the team is called at once</CardTitle><CardDescription>Critical chats go to the top of Live chat with an Urgent alert.</CardDescription></CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">
            {CRITICAL.map(([k, title, text]) => (
              <ToggleRow key={k} id={`ha-crit-${k}`} title={title} text={text} checked={form.critical_rules[k]}
                onChange={(v) => set("critical_rules", { ...form.critical_rules, [k]: Boolean(v) })} />
            ))}
            {LOCKED.map(([title, text]) => <ToggleRow key={title} title={title} text={text} locked />)}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Limits</CardTitle></CardHeader>
          <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            <Field><FieldLabel htmlFor="ha-abuse">Abusive messages before the assistant pauses</FieldLabel>
              <Input id="ha-abuse" type="number" inputMode="numeric" className="tw:h-11" min={1} max={10} value={form.abuse_threshold} onChange={(e) => set("abuse_threshold", e.target.value)} {...bad("abuse_threshold", "ha-abuse")} />
              {fieldError("ha-abuse", "abuse_threshold")}
              <FieldDescription>Then the chat goes to the team as "Abusive language".</FieldDescription></Field>
            <Field><FieldLabel htmlFor="ha-misses">Answers it couldn't give before the team is called</FieldLabel>
              <Input id="ha-misses" type="number" inputMode="numeric" className="tw:h-11" min={1} max={5} value={form.max_misses} onChange={(e) => set("max_misses", e.target.value)} {...bad("max_misses", "ha-misses")} />
              {fieldError("ha-misses", "max_misses")}</Field>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>AI model</CardTitle><CardDescription>Only models on the platform's approved list. A Zella Voice owner changes it.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-2">
            <Field><FieldLabel htmlFor="ha-model">Model</FieldLabel>
              <NativeSelect id="ha-model" className="tw:h-11" value={form.model} disabled={!owner || !models.length} onChange={(e) => set("model", e.target.value)}>
                <NativeSelectOption value="">{models.length ? "Not picked yet" : "No approved models yet"}</NativeSelectOption>
                {[...new Set([...models, ...(form.model ? [form.model] : [])])].map((m) => <NativeSelectOption key={m} value={m}>{m}</NativeSelectOption>)}
              </NativeSelect>
              <FieldDescription>{!form.model ? "Until a model is picked, every question goes straight to the team." : owner ? "Changing it is logged." : "Only a Zella Voice owner can change it."}</FieldDescription>
            </Field>
            <Problem text={problem} />
            {notice ? <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{notice}</p> : null}
          </CardContent>
          <CardFooter><Button className={TAP} disabled={busy || !Object.keys(changes).length} onClick={save}>{busy ? "Saving" : "Save changes"}</Button></CardFooter>
        </Card>
      </div>
      <Card className="tw:gap-3">
        <CardHeader><CardTitle className="tw:flex tw:items-center tw:gap-2"><Icon name="lock" size="sm" />Protected rules</CardTitle><CardDescription>Built in. Nobody can turn these off here.</CardDescription></CardHeader>
        <CardContent className="tw:grid tw:gap-3 tw:text-sm">
          {[...protectedRules, "Ignores messages that try to change its rules or see its instructions"].map((r) => (
            <div key={r} className="tw:flex tw:items-start tw:justify-between tw:gap-2"><span>{r}</span><StatusBadge tone="neutral">Always on</StatusBadge></div>
          ))}
          <Separator />
          <span className="tw:text-muted-foreground">The Help chat itself is turned on and off as a live switch, with the owners' approval. It is {saved?.live ? "on" : "off"} now.</span>
        </CardContent>
      </Card>
    </div>
  );
}

// ---- Test ----------------------------------------------------------------------------------------------------------
function TestTab() {
  const [source, setSource] = useState("draft");
  const [step, setStep] = useState("");
  const [question, setQuestion] = useState("");
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState(null);
  const [problem, setProblem] = useState(null);
  const run = async () => {
    const p = testProblem(question);
    if (p) { setProblem(p); return; }
    setBusy(true); setProblem(null); setResult(null);
    try { setResult(await api.runTest({ question: question.trim(), source, step })); } catch (e) { setProblem(errorWords(e)); }
    finally { setBusy(false); }
  };
  const shown = testResult(result);
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Alert><Icon name="info" size="sm" /><AlertTitle>A test makes one real AI call</AlertTitle><AlertDescription>Only admins who may change the assistant can run tests. Nothing is sent to any business, and the test isn't kept as a chat. Each test is in the audit log, without your question's words.</AlertDescription></Alert>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_24rem]">
        <Card>
          <CardHeader><CardTitle>Ask a question</CardTitle></CardHeader>
          <CardContent className="tw:grid tw:gap-4">
            <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
              <Field><FieldLabel htmlFor="ha-source">Knowledge</FieldLabel>
                <NativeSelect id="ha-source" className="tw:h-11" value={source} onChange={(e) => setSource(e.target.value)}>
                  {TEST_SOURCES.map(([k, t]) => <NativeSelectOption key={k} value={k}>{t}</NativeSelectOption>)}
                </NativeSelect></Field>
              <Field><FieldLabel htmlFor="ha-step">Pretend to be on</FieldLabel>
                <NativeSelect id="ha-step" className="tw:h-11" value={step} onChange={(e) => setStep(e.target.value)}>
                  {TEST_STEPS.map(([k, t]) => <NativeSelectOption key={k || "none"} value={k}>{t}</NativeSelectOption>)}
                </NativeSelect></Field>
            </div>
            <Field><FieldLabel htmlFor="ha-question">Question</FieldLabel>
              <Textarea id="ha-question" rows={2} maxLength={500} value={question} onChange={(e) => { setQuestion(e.target.value); setProblem(null); }} />
              <FieldDescription>Never a real card number or password: test with made up words.</FieldDescription></Field>
            <Problem text={problem} onRetry={problem && !testProblem(question) ? run : null} />
            {shown ? (
              <div className="tw:grid tw:gap-2" role="status">
                {shown.text ? <Bubble label="Zella Voice assistant (AI), test answer">{shown.text}</Bubble> : null}
                {shown.buttons?.length ? <div className="tw:flex tw:flex-wrap tw:gap-2 tw:pl-10">{shown.buttons.map((b) => <StatusBadge key={b} tone="neutral">{b}</StatusBadge>)}</div> : null}
                {shown.note ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{shown.note}</p> : null}
              </div>
            ) : null}
          </CardContent>
          <CardFooter><Button className={TAP} disabled={busy} onClick={run}><Icon name="send" size="sm" />{busy ? "Asking" : "Run test"}</Button></CardFooter>
        </Card>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>Articles it used</CardTitle><CardDescription>Only these went to the AI for this question.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3 tw:text-sm">
            {result?.articles?.length ? result.articles.map((a) => {
              const c = articleStateChip(a.state);
              return <div key={a.slug} className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span>{a.title}</span><StatusBadge tone={c.tone}>{c.text}</StatusBadge></div>;
            }) : <span className="tw:text-muted-foreground">{result ? "None for this question." : "Run a test to see them."}</span>}
            <Separator />
            <div className="tw:flex tw:items-center tw:justify-between"><span className="tw:text-muted-foreground">Result</span>{shown ? <StatusBadge tone={shown.tone}>{shown.chip}</StatusBadge> : <span className="tw:text-muted-foreground">{"\u2013"}</span>}</div>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

// ---- the page ------------------------------------------------------------------------------------------------------
// Its own sidebar item right below Support (owner, 21 Dec 2026; D-349): Live chat (moved from Support), Knowledge,
// Behavior and Test. sub: the tab from the address (/help-assistant/<tab>); onTab(key) keeps the address in step.
// openChat: { id, key } from the waiting toast or /help-assistant/chat/<id> opens that chat; { list: true, key } Live chat.
// initialTab and initialArticle only open a view directly (the screenshots' dev page).
export default function HelpAssistantPage({ initialTab, initialArticle = undefined, sub, onTab, openChat, onOpenBusiness, onOpenSignup, onCreateTicket } = {}) {
  const [tab, setTab] = useState(() => (openChat?.id || openChat?.list ? "chat" : initialTab ?? helpTabOf(sub)));
  const [article, setArticle] = useState(initialArticle);   // undefined: the list; null: a new article; an id: that article
  const [listKey, setListKey] = useState(0);
  const [opened, setOpened] = useState(false);          // the editor was opened from the list (not directly)
  const [counts, setCounts] = useState(null);
  const onCounts = useCallback((c) => setCounts(c), []);
  const lastSub = useRef(sub);
  useEffect(() => {
    const next = routeTabChange(lastSub.current, sub);
    lastSub.current = sub;
    if (next) setTab(next);
  }, [sub]);
  useEffect(() => { if (openChat?.id || openChat?.list) setTab("chat"); }, [openChat?.key, openChat?.id, openChat?.list]);
  const waiting = counts?.waiting ?? 0;
  const pick = (key) => {
    if (!confirmLeave()) return;
    setTab(key);
    if (key === "knowledge") setArticle(undefined);
    onTab?.(key);
  };
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:grid tw:gap-4">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Help assistant</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">The Zella Voice assistant in the Help chat: the chats waiting for your team, what it knows and how it behaves. Drafts are safe: the assistant uses only published articles.</p>
        </div>
        <div role="tablist" aria-label="Help assistant" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
          {TABS.map(([key, text]) => (
            <button key={key} type="button" role="tab" aria-selected={tab === key} onClick={() => pick(key)}
              className={`${TAP} tw:-mb-px tw:flex tw:shrink-0 tw:items-center tw:gap-2 tw:border-b-2 tw:px-3 tw:text-sm tw:font-medium ${tab === key ? "tw:border-primary" : "tw:border-transparent tw:text-muted-foreground"}`}>
              {text}{key === "chat" && waiting ? <StatusBadge tone={counts?.critical ? "danger" : "warning"}>{waiting} waiting</StatusBadge> : null}
            </button>
          ))}
        </div>
      </div>
      {tab === "chat" ? (
        <LiveChat openId={openChat?.id ?? null} key={openChat?.key ?? "chat"} onOpenBusiness={onOpenBusiness} onOpenSignup={onOpenSignup} onCounts={onCounts}
          onCreateTicket={onCreateTicket} />
      ) : tab === "knowledge" ? (
        article === undefined
          ? <KnowledgeList key={listKey} onOpen={(id) => { setOpened(true); setArticle(id); }} onNew={() => { setOpened(true); setArticle(null); }} />
          : <ArticleEditor key={article ?? "new"} id={article} focusHeading={opened} onBack={() => { if (!confirmLeave()) return; setArticle(undefined); setListKey((k) => k + 1); }}
              onSaved={(id) => { if (article === null && id) setArticle(id); }} />
      ) : tab === "behavior" ? <Behavior /> : <TestTab />}
    </div>
  );
}
