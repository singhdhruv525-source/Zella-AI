// Tasks: a day board (D-370, owner approved 24 Dec 2026; ARCHITECTURE 18.4b). /app/tasks is the board; ?view=list and ?view=done are its
// lists; /app/follow keeps the approvals and dates of the records. Staff change their own tasks and those nobody has, never someone
// else's (D-231, D-361).
import { useEffect, useRef, useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { useRoster } from "../BusinessLeads";
import { PAGE_SIZE, explain, loadPeople, plural, useLoad } from "../BusinessShared";
import { initials, personName } from "../BusinessUI";
import { formatLongDate, todayInput } from "../businessTime";
import { mayWorkOn } from "../crm/assignee";
import { taskTitle } from "../crm/taskTitle";
import { dayBounds } from "../home/homeReads";
import { allRows } from "../home/useCard";
import { keepaliveReady, sendKeepalive } from "../navigation/keepalive";
import { usePendingViews } from "../navigation/PhoneNav";
import { usePhoneUi } from "../navigation/phoneContext";
import { createPendingStore, deferChange, pendingToastText, undoAll } from "../navigation/phoneHelpers";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { receptionistName as receptionistOf } from "../receptionistName";
import { navigate, usePlace } from "../router";
import { supabase } from "../supabase";
import { FollowThrough } from "./FollowThrough";
import { Board, Day, NextUp } from "./TaskBoard";
import { DoneList, TaskList } from "./TaskList";
import { DayPanel, DuplicateDetails, NewTaskModal, TaskDetails, incomingName } from "./TaskPanel";
import { columnOf, dayOf, inOrder, laterToday, leftSentence, nextStep, nextUp, notYet, viewHref, viewIn, whoHas } from "./tasksModel";

const FACES = 4, DONE_TODAY = 200;
const NOT_YET = "This change is available after the next Zella Voice update. Nothing was changed.";

export function TasksSection({ page, workspace, base, can, types, refreshKey, onNotice, onOpenPerson, onChanged, onGo }) {
  const tz = workspace.timezone, me = workspace.user_id;
  const { search } = usePlace();
  const stopped = useStopped();   // the failed payment stop: no task can be added or changed (R12b)
  const canWrite = workspace.role !== "viewer" && !stopped;
  const canDecide = canWrite && ["owner", "admin", "manager"].includes(workspace.role);   // a refund: the database refuses staff
  const mine = (t) => mayWorkOn(workspace, t.assigned_to, { nobody: true });   // staff: never someone else's task (D-231)
  const receptionist = receptionistOf(workspace);
  const roster = useRoster(workspace);
  const ui = usePhoneUi();
  const messages = can("inbox"), follow = can("follow"), view = viewIn(page, search);
  const [adding, setAdding] = useState(null);   // "", "today" or "later": where the new task starts
  const [openId, setOpenId] = useState(null);
  const [picking, setPicking] = useState(null);   // the task whose new day is being chosen
  const [review, setReview] = useState(null);
  const [who, setWho] = useState(null);   // only this person's tasks; "": nobody's
  const [skipped, setSkipped] = useState([]);
  const [moved, setMoved] = useState({});   // changes being saved, shown at once
  const [answered, setAnswered] = useState([]);   // approvals answered here, until they are read again
  const [donePage, setDonePage] = useState(0);
  const box = useRef(null);
  // what is late or due changes with the clock, also while nobody presses anything
  const [, tick] = useState(0);
  useEffect(() => { const timer = setInterval(() => tick((n) => n + 1), 60000); return () => clearInterval(timer); }, []);
  // the app keeps the waiting changes (navigation/PhoneNav.jsx usePendingStore): leaving Tasks neither sends them early
  // nor loses their Undo; a page outside the app (no store given) keeps its own
  const [ownStore] = useState(createPendingStore);
  const store = ui.pending ?? ownStore;

  // ---------- What it reads ----------
  // every open task, so no column is cut short and the counts are whole, with what was finished today
  const todo = useLoad(async () => {
    // every read notes the quick changes already settled when it starts; once its data is on screen (the effect below),
    // exactly those give way
    const settledBefore = store.settledSnapshot(), { start } = dayBounds(todayInput(tz), tz);
    const [rows, done] = await Promise.all([
      allRows((from, to) => supabase.from("crm_tasks").select("*").eq("business_id", workspace.id).eq("status", "open").order("due_at", { ascending: true, nullsFirst: false }).order("id").range(from, to)),
      supabase.from("crm_tasks").select("*", { count: "exact" }).eq("business_id", workspace.id).eq("status", "done").gte("completed_at", start.toISOString()).order("completed_at", { ascending: false }).order("id").limit(DONE_TODAY),
    ]);
    if (done.error) throw done.error;
    return { rows, done: done.data, doneCount: done.count ?? done.data.length, settledBefore };
  }, [workspace.id, refreshKey]);
  // a task sent while this page is open stays hidden until the list has been read fresh: a failed refresh would
  // otherwise bring the completed or dismissed task back next to the error
  const views = usePendingViews(store, () => { todo.reload(); }, "tasks");
  useEffect(() => { if (todo.data?.settledBefore) store.clearSettledSnapshot(todo.data.settledBefore, "tasks"); }, [todo.data, store]);
  useEffect(() => (store === ownStore ? () => { ownStore.flushAll(); } : undefined), [store, ownStore]);
  const done = useLoad(async () => {
    if (view !== "done") return null;
    const { data, count, error } = await supabase.from("crm_tasks").select("*", { count: "exact" }).eq("business_id", workspace.id).neq("status", "open")
      .order("completed_at", { ascending: false, nullsFirst: false }).order("id").range(donePage * PAGE_SIZE, (donePage + 1) * PAGE_SIZE - 1);
    if (error) throw error;
    return { page: donePage, rows: data, total: count ?? data.length };
  }, [workspace.id, refreshKey, view === "done", donePage, todo.data]);
  const dups = useLoad(async () => {
    const { data, count, error } = await supabase.from("duplicate_reviews").select("*", { count: "exact" }).eq("business_id", workspace.id).eq("status", "open").order("created_at", { ascending: false }).limit(50);
    if (error) throw error;
    return { rows: data, total: count ?? data.length, people: await loadPeople(data.map((d) => d.customer_id)) };
  }, [workspace.id, refreshKey]);
  const waiting = useLoad(async () => {
    if (!follow) return null;
    const { data, error } = await supabase.rpc("zella_workflow_due", { p_business_id: workspace.id, p_days: 14 });
    if (error) throw error;
    return data;
  }, [workspace.id, refreshKey, follow]);

  // ---------- The tasks, as they are now ----------
  const rows = (todo.data?.rows ?? []).map((t) => (moved[t.id] ? { ...t, ...moved[t.id] } : t));
  const open = rows.filter((t) => !views.get(t.id)?.hidden);
  // ticked a moment ago: already under Done today, until the server's own list has it
  const justDone = rows.filter((t) => views.get(t.id)?.done).map((t) => ({ ...t, status: "done", completed_at: views.get(t.id).at, completed_by: me }));
  const doneToday = [...justDone, ...(todo.data?.done ?? []).filter((t) => !justDone.some((j) => j.id === t.id))];
  const day = dayOf(open, doneToday, tz), team = whoHas(open, roster.nameOf);
  const theirs = (t) => who === null || (t.assigned_to ?? "") === who, theyDid = (t) => who === null || (t.completed_by ?? t.assigned_to ?? "") === who;
  const seen = open.filter(theirs), columns = { late: [], today: [], later: [], done: doneToday.filter(theyDid) };
  for (const t of inOrder(seen)) columns[columnOf(t, tz)].push(t);
  const doneTotal = who === null ? Math.max(doneToday.length, todo.data?.doneCount ?? 0) : columns.done.length;
  const next = canWrite ? nextUp(open, { me, tz, skipped }) : null;

  const ids = [...new Set([...open, ...doneToday, ...(done.data?.rows ?? [])].map((t) => t.customer_id).filter(Boolean))].sort();
  const people = useLoad(async () => Object.assign({}, ...await Promise.all(Array.from({ length: Math.ceil(ids.length / 100) }, (_, n) => loadPeople(ids.slice(n * 100, (n + 1) * 100))))), [ids.join(",")]);
  const personOf = (t) => people.data?.[t.customer_id];
  const stepOf = (t) => nextStep(t, personOf(t), { messages });

  const opened = openId && [...open, ...doneToday, ...(done.data?.rows ?? [])].find((t) => t.id === openId);
  const readStory = (id) => async () => {
    if (!id) return null;
    const { data, error } = await supabase.rpc("zella_task_story", { p_task_id: id });
    if (notYet(error)) return null;
    if (error) throw error;
    return { id, ...data };
  };
  const story = useLoad(readStory(openId), [openId, refreshKey]);
  const nextStory = useLoad(readStory(view === "board" ? next?.id : null), [view === "board" ? next?.id : null, refreshKey]);
  const storyFor = (load, id) => (load.data?.id === id ? load.data : null);

  const reload = () => { todo.reload(); dups.reload(); };
  const saved = (message) => { onNotice(message); reload(); onChanged?.(); };

  // ---------- What it changes ----------
  // done, or dismissed (cancel), or an approval answered: it leaves at once with Undo and is sent once the Undo window has passed, so
  // Undo never needs to reopen anything; if sending fails it comes back (approved for phones 25 Nov 2026, P19)
  function later(id, shown, [name, args], words, failed, { back, sent } = {}) {
    if (store.has(id)) return false;
    const change = deferChange({
      commit: async () => {
        const { error: failure } = await supabase.rpc(name, args);
        if (failure) throw failure;
        store.succeed(id);
        sent?.();
        onChanged?.();
      },
      revert: () => { store.rollback(id); back?.(); },   // this change only: an earlier settled one stays until a read acknowledges it
      beacon: () => sendKeepalive("rpc", name, args),
      beaconReady: keepaliveReady,
      onError: (err) => ui.toast(`${failed} ${explain(err)}`),
    });
    store.add(id, change, shown);
    ui.toast(pendingToastText(words, store.waiting()), { undo: () => undoAll(store.changes()) });
    return true;
  }
  function quickDone(t, cancel = false) {
    // the keyboard goes on with the next task, not back to the top of the page
    const cards = [...(box.current?.querySelectorAll("[data-task]") ?? [])], at = cards.findIndex((c) => c.dataset.task === t.id), focus = (cards[at + 1] ?? cards[at - 1])?.dataset.task;
    if (!later(t.id, { hidden: true, done: !cancel, at: new Date().toISOString() }, ["zella_complete_task", cancel ? { p_task_id: t.id, p_cancel: true } : { p_task_id: t.id }],
      cancel ? "Task dismissed" : "Task completed", `Couldn't ${cancel ? "dismiss it" : "complete it"}. The task is back on the board.`)) return;
    setTimeout(() => { if (document.activeElement === document.body) (box.current?.querySelector(`[data-task="${focus}"]`) ?? box.current?.querySelector('[role="tab"][aria-selected="true"]'))?.focus({ preventScroll: true }); }, 0);
  }
  function answer(a, decision) {
    if (later(a.id, { hidden: true }, ["zella_approval_decide", { p_id: a.id, p_decision: decision, p_method: "internal", p_approver_customer_id: null, p_note: null }],
      decision === "approved" ? "Approved" : "Declined", "Your decision wasn't saved. Try again.", { back: () => setAnswered((l) => l.filter((x) => x !== a.id)), sent: () => waiting.reload() })) setAnswered((l) => [...l, a.id]);
  }
  // its day, or who has it: shown at once, put back if it can't be saved
  async function change(t, changes, { undo = true } = {}) {
    if (moved[t.id]) return false;
    setMoved((m) => ({ ...m, [t.id]: changes }));
    const { error: failure } = await supabase.rpc("zella_task_change", { p_task_id: t.id, p_changes: changes });
    if (!failure) await todo.reload();
    setMoved((m) => { const rest = { ...m }; delete rest[t.id]; return rest; });
    if (failure) { ui.toast(notYet(failure) ? NOT_YET : `The change wasn't saved. ${explain(failure)}`); return false; }
    onChanged?.();
    if (openId === t.id) story.reload();
    const before = Object.fromEntries(Object.keys(changes).map((k) => [k, t[k] ?? null])), where = "due_at" in changes ? columnOf({ due_at: changes.due_at }, tz) : null;
    ui.toast(where ? (where === "today" ? "Due date set to today" : "Due date changed") : changes.assigned_to ? `Assigned to ${changes.assigned_to === me ? "you" : roster.nameOf[changes.assigned_to] ?? "your team member"}` : "Unassigned", undo ? { undo: () => change({ ...t, ...changes }, before, { undo: false }) } : undefined);
    return true;
  }
  const toToday = (t) => { const at = laterToday(tz); return at ? change(t, { due_at: at }) : setPicking(t); };
  const drop = (t, column) => (column === "done" ? quickDone(t) : column === "today" ? toToday(t) : setPicking(t));
  async function note(t, text) {
    const { error: failure } = await supabase.rpc("zella_task_note", { p_task_id: t.id, p_body: text });
    if (failure) { ui.toast(notYet(failure) ? NOT_YET : `Your note wasn't saved. ${explain(failure)}`); return false; }
    story.reload(); nextStory.reload();
    return true;
  }
  async function reopen(t) {
    const { error: failure } = await supabase.rpc("zella_task_reopen", { p_task_id: t.id });
    if (failure) { ui.toast(notYet(failure) ? NOT_YET : `The task wasn't reopened. ${explain(failure)}`); return false; }
    saved("Task reopened.");
    return true;
  }
  const toConversation = (id) => navigate(`${base}/inbox?open=${id}`);
  const go = (step) => (step.conversation ? toConversation(step.conversation) : navigate(`${base}/inbox?to=${step.write}`));

  // ---------- On screen ----------
  const waits = (waiting.data?.approvals ?? []).filter((a) => !a.expired && !answered.includes(a.id));
  // a refund is the business's own decision, for a manager or above; any other answer is a customer's, written down in its record
  const approvals = { count: waits.length, first: waits[0], ours: canDecide ? waits.find((a) => a.kind === "refund") : null, answer };
  const pairs = who === null ? (dups.data?.rows ?? []).map((d) => ({ ...d, names: `${taskTitle(incomingName(d) ?? "Unnamed")} and ${taskTitle(personName(dups.data.people[d.customer_id]) ?? "Unnamed")}` })) : [];
  const faces = team.filter((w) => w.id).slice(0, FACES), only = who === null ? null : who ? roster.nameOf[who] ?? "Team member" : "Unassigned";
  const shared = { tz, receptionist, nameOf: roster.nameOf, onOpen: (t) => setOpenId(t.id), onDone: quickDone, onGo: go };
  const main = ["board", "list"].includes(view), nextPerson = next && personOf(next);
  return (
    <div ref={box} className="zv tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
        <div>
          {!main && <Button variant="ghost" className="tw:-ms-3" onClick={() => navigate(viewHref(base, "board"))}><Icon name="arrow_back" size="sm" />Back to the board</Button>}
          <h1 className="tw:m-0 tw:text-2xl tw:font-bold">{view === "follow" ? "Approvals and dates" : view === "done" ? "Completed tasks" : "Tasks"}</h1>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{view === "follow" ? "Pending approvals, upcoming dates and open issues across your records" : view === "done" ? "Completed and dismissed tasks, newest first" : `${formatLongDate(new Date(), tz)} · ${todo.data ? leftSentence(day) : ""}`}</p>
        </div>
        {main && (
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:max-sm:w-full">
            {faces.length > 1 && <div role="group" aria-label="Whose tasks" className="tw:flex tw:items-center tw:max-sm:hidden">
              {faces.map((w) => { const name = roster.nameOf[w.id] ?? "Team member"; return <button key={w.id} type="button" title={name} aria-label={`Only ${name}, ${plural(w.count, "open task")}`} aria-pressed={who === w.id} onClick={() => setWho(who === w.id ? null : w.id)} className="tw:grid tw:size-[var(--zella-tap-min)] tw:-ms-2 tw:cursor-pointer tw:place-items-center tw:rounded-full tw:bg-transparent tw:p-0 tw:outline-none tw:first:ms-0 tw:focus-visible:z-10 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring"><Avatar className={`tw:size-9 tw:border-2 ${who === w.id ? "tw:border-[var(--zella-live)]" : "tw:border-background"}`}><AvatarFallback>{initials(name)}</AvatarFallback></Avatar></button>; })}
            </div>}
            <Tabs value={view} onValueChange={(v) => navigate(viewHref(base, v))} activationMode="manual"><TabsList aria-label="How to see the tasks" className="tw:h-[var(--zella-tap-min)]!"><TabsTrigger value="board" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="view_kanban" size="sm" />Board</TabsTrigger><TabsTrigger value="list" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="format_list_bulleted" size="sm" />List</TabsTrigger></TabsList></Tabs>
            {canWrite && <Button data-pn-page-action className="tw:max-sm:ms-auto" onClick={() => setAdding("")}><Icon name="add" size="sm" />Add task</Button>}
          </div>
        )}
      </div>
      {stopped && workspace.role !== "viewer" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{PAYMENT_STOP_READ_ONLY}</p>}
      {view === "follow" ? <Card className="tw:gap-0 tw:overflow-hidden tw:py-0 tw:pt-4"><FollowThrough workspace={workspace} types={types} refreshKey={refreshKey} can={can} onGo={onGo} /></Card>
        : view === "done" ? <DoneList done={done} page={donePage} size={PAGE_SIZE} onPage={setDonePage} personOf={personOf} canWrite={canWrite} mine={mine} {...shared} />
        : !todo.data ? (todo.error ? <StateView state="error" title="The tasks didn't load" detail={todo.error} onRetry={todo.reload} retrying={todo.loading} /> : <StateView state="loading" rows={6} />) : (
          <>
            {todo.error && <Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={todo.reload}>Try again</Button>}>{todo.error}</Notice>}
            {people.error && <Notice tone="warning" icon="person" role="alert" title="The names didn't load" action={<Button variant="outline" onClick={people.reload}>Try again</Button>}>Tasks are up to date, but customer names are missing.</Notice>}
            {dups.error && <Notice tone="warning" icon="group" role="alert" title="Possible duplicates didn't load" action={<Button variant="outline" onClick={dups.reload}>Try again</Button>}>{dups.error}</Notice>}
            {waiting.error && <Notice tone="warning" icon="approval" role="alert" title="Approvals didn't load" action={<Button variant="outline" onClick={waiting.reload}>Try again</Button>}>{waiting.error}</Notice>}
            {view === "board" && (
              <div className={canWrite ? "tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1.7fr)_minmax(0,1fr)]" : undefined}>
                {canWrite && <NextUp task={next} person={nextPerson} about={nextPerson?.created_at ? `added in ${new Intl.DateTimeFormat("en-US", { month: "long", year: "numeric", timeZone: tz }).format(new Date(nextPerson.created_at))}` : ""} story={next && storyFor(nextStory, next.id)} step={next && stepOf(next)} tz={tz} receptionist={receptionist}
                  canChange busy={Boolean(next && moved[next.id])} onGo={go} onDone={quickDone} onLater={laterToday(tz) ? toToday : null} onOpen={(t) => setOpenId(t.id)} onSkip={(t) => setSkipped((l) => [...l.filter((x) => x !== t.id), t.id])} />}
                <Day day={day} who={team} receptionist={receptionist} approvals={approvals} onFollow={follow ? () => navigate(viewHref(base, "follow")) : null} onWho={setWho} />
              </div>
            )}
            {who !== null && <p role="status" className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm">{who ? `Assigned to ${only}` : "Unassigned tasks"}<Button variant="outline" onClick={() => setWho(null)}>Clear</Button></p>}
            {view === "board" ? <Board columns={columns} doneTotal={doneTotal} dups={pairs} personOf={personOf} stepOf={stepOf} mayChange={(t) => canWrite && mine(t)} canMove={canWrite && !ui.phone} onDrop={drop} onAdd={canWrite ? setAdding : null} onSeeDone={() => { setDonePage(0); navigate(viewHref(base, "done")); }} onReview={setReview} {...shared} />
              : <TaskList columns={columns} personOf={personOf} stepOf={stepOf} phone={ui.phone} canWrite={canWrite} mine={mine} {...shared} />}
          </>
        )}
      {adding !== null && <NewTaskModal workspace={workspace} day={adding} onClose={() => setAdding(null)} onSaved={(m) => { setAdding(null); saved(m); }} />}
      {picking && <DayPanel task={picking} tz={tz} onPick={(at) => change(picking, { due_at: at })} onClose={() => setPicking(null)} />}
      {opened && <TaskDetails key={opened.id} task={opened} person={personOf(opened)} personFailed={Boolean(opened.customer_id && people.error)} story={{ ...story, data: storyFor(story, opened.id) }} step={stepOf(opened)} tz={tz} receptionist={receptionist} roster={roster} workspace={workspace} stopped={stopped}
        mayChange={opened.status === "open" && canWrite && mine(opened)} mayReopen={opened.status !== "open" && canWrite && mine(opened) && !store.has(opened.id)} onDone={quickDone} onChange={change} onNote={note} onReopen={reopen} onGo={go}
        onConversation={messages ? toConversation : null} onCall={can("calls") ? (id) => navigate(`${base}/calls?call=${id}`) : null} onOpenPerson={onOpenPerson} onClose={() => setOpenId(null)} />}
      {review && <DuplicateDetails review={review} existing={dups.data?.people[review.customer_id]} mayChange={canWrite} onClose={() => setReview(null)} onSaved={(m) => { setReview(null); saved(m); }} />}
    </div>
  );
}
