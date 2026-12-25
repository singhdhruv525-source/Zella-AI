import { useCallback, useContext, useEffect, useRef, useState } from "react";
import { ListTools } from "./navigation/phoneContext";
import { supabase } from "./supabase";
import { authErrorIs } from "./authCodes";
import { EmptyState } from "./ui/EmptyState";
import { ZellaLoader } from "./ui/ZellaLoader";
import { humanize } from "./copy/labels";
import { blockCovers } from "./schedulingLogic";
import { countWord } from "./lib/format";

// Small pieces shared by the business app pages and the person profile.

export const SOURCE_LABELS = {
  manual: "Team", phone: "Phone", walk_in: "Walk in", website: "Website", google: "Google",
  meta: "Meta", referral: "Referral", call: "Call", voice: "Voice AI", other: "Other",
};
export const APPT_TONE = { scheduled: "warning", confirmed: "success", completed: "info", cancelled: "", no_show: "danger" };
export const APPT_LABEL = { scheduled: "Scheduled", confirmed: "Confirmed", completed: "Completed", cancelled: "Canceled", no_show: "No show" };
export const PAGE_SIZE = 25;

export { callResult, isAnswered } from "./copy/labels";

export const sourceLabel = (s) => SOURCE_LABELS[s] ?? (s ? humanize(s) : "Other");
export const plural = countWord;
export const clock = (seconds) =>
  seconds || seconds === 0 ? `${Math.floor(seconds / 60)}:${String(Math.round(seconds % 60)).padStart(2, "0")}` : "None";

export function PageHead({ crumb, title, sub, children }) {
  const tools = useContext(ListTools);
  return (
    <>
      <div className="ba-page-head">
        <div>
          <div className="ba-crumb">{crumb}</div>
          <h1>{title}</h1>
          {sub && <p>{sub}</p>}
        </div>
        {children && <div className="ba-page-actions">{children}</div>}
      </div>
      {tools}
    </>
  );
}

export function Segment({ value, onChange, options, label }) {
  return (
    <div className="ba-segment" role="tablist" aria-label={label}>
      {options.map(([key, text]) => (
        <button key={key} type="button" role="tab" aria-selected={value === key} className={value === key ? "active" : ""} onClick={() => onChange(key)}>
          {text}
        </button>
      ))}
    </div>
  );
}

// A "Loading…" title is a wait, not an empty state: the CRM pages pass one while their data is pending.
// alert: a failed load, announced at once with its retry (the empty state's role becomes alert). An "error" icon
// means a failed load, so it is an alert unless the page says otherwise.
// compact by default: the CRM shows its empty states inside panels and cards, so a second bordered card would nest.
export function Empty({ title, icon = "inbox", children, action, alert = icon === "error", compact = true }) {
  if (typeof title === "string" && /^loading\b/i.test(title)) return <ZellaLoader label={title.replace(/[.…]+$/, "")} />;
  return <EmptyState compact={compact} icon={icon} title={title} action={action} alert={alert}>{children}</EmptyState>;
}

// `plain`: the error already says what didn't load ("Your receptionist's settings didn't load."), so it stands alone.
export function Notice({ error, onRetry, plain = false }) {
  if (!error) return null;
  return (
    <div className="ba-banner error">
      <span>{plain ? error : <>Couldn't load this page: {error}</>}</span>
      {onRetry && <button type="button" className="ba-btn sm" onClick={onRetry}>Try again</button>}
    </div>
  );
}

// Runs a loader and keeps rows, loading and error state together.
/**
 * Run loader on mount and when deps change, returning data, error, loading, and reload.
 * Only the latest request can publish a result; cleanup discards pending results.
 * New requests retain prior data and clear errors. Loader failures become friendly
 * error text with prior data retained, rather than rejecting the reload promise.
 * reload() resolves to true when that read put fresh data on screen, and to false when it failed or a newer read
 * overtook it (callers that ignore the result are unaffected).
 */
export function useLoad(loader, deps) {
  const [state, setState] = useState({ data: null, error: "", loading: true });
  const sequence = useRef(0);
  const run = useCallback(async () => {
    const request = ++sequence.current;
    setState((s) => ({ ...s, loading: true, error: "" }));
    try {
      const data = await loader();
      if (request !== sequence.current) return false;
      setState({ data, error: "", loading: false });
      return true;
    } catch (err) {
      if (request !== sequence.current) return false;
      setState((s) => ({ ...s, error: friendly(err), loading: false }));
      return false;
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  useEffect(() => {
    run();
    return () => { sequence.current++; };
  }, [run]);
  return { ...state, reload: run };
}

export function orThrow(result) {
  if (result.error) throw result.error;
  return result.data ?? [];
}

// Names of the people referenced by other records.
export async function loadPeople(ids) {
  const unique = [...new Set(ids.filter(Boolean))];
  if (!unique.length) return {};
  const rows = orThrow(await supabase.from("customers").select("id, first_name, last_name, company_name, phone, email, address, created_at, do_not_contact, do_not_call, do_not_sms, do_not_email").in("id", unique));
  return Object.fromEntries(rows.map((p) => [p.id, p]));
}

// hasNext / busy: for lists paged by the server (Batch 3), where the server says whether another page exists
/**
 * Render adjacent-page controls using zero-based page indices in onPage.
 * hasNext overrides the page-count estimate when supplied; busy disables navigation.
 * size controls when a first page needs only a total with no controls.
 */
export function Pager({ page, pages, total, onPage, noun, nounMany, hasNext, busy = false, size = PAGE_SIZE }) {
  const more = hasNext ?? page < pages - 1;
  if (total <= size && page === 0 && !more) return <div className="ba-table-foot"><span>{plural(total, noun, nounMany)}</span></div>;
  return (
    <div className="ba-table-foot">
      <span>{plural(total, noun, nounMany)}, page {page + 1} of {Math.max(pages, page + 1)}</span>
      <div className="ba-page-actions">
        <button type="button" className="ba-btn sm" disabled={page === 0 || busy} onClick={() => onPage(page - 1)}>Previous</button>
        <button type="button" className="ba-btn sm" disabled={!more || busy} onClick={() => onPage(page + 1)}>Next</button>
      </div>
    </div>
  );
}

export function transcriptLines(transcript) {
  if (!transcript) return [];
  if (typeof transcript === "string") return transcript.split("\n").map((t) => t.trim()).filter(Boolean).map((text) => ({ who: "", text }));
  if (Array.isArray(transcript)) {
    // at: seconds from the start, only when the transcript was saved with them
    return transcript.map((m) => ({ who: m.role ?? m.speaker ?? "", text: m.text ?? m.content ?? m.message ?? "", ...(Number.isFinite(m.secondsFromStart) ? { at: m.secondsFromStart } : {}) })).filter((m) => m.text);
  }
  return [{ who: "", text: JSON.stringify(transcript) }];
}


const NEEDS_UPDATE = "This isn't switched on for your workspace yet. Ask the Zella Voice team.";
// Short codes raised by the database functions, in plain words.
const CODES = {
  CALL_IN_PROGRESS: "This call is still going on. Try again when it has ended.",
  NOT_INBOUND: "Only a call someone made to you can be marked as spam.",
  NOT_ALLOWED: "You don't have permission to do that in this workspace.",
  NOT_SIGNED_IN: "Your session has ended. Please sign in again.",
  REASON_REQUIRED: "Pick a reason first.",
  TASK_CLOSED: "This task is already finished. Open it again to change it.",
  TOO_MANY: "That's as many as fit here. Nothing was added.",
  ALREADY_OPEN: "There is already an open task of this kind for this person. Nothing was changed.",
  CUSTOMER_ERASED: "This person was deleted at their request, so nothing about them can be changed.",
  BAD_INPUT: "Something in the form isn't valid. Check it and try again.",
  CAP_ABOVE_PLAN: "That's above your monthly spend cap. Raise your spend cap in Billing and subscription first. Nothing changed.",
  APPROVAL_REQUIRED: "A second owner or admin must approve this first. A request has been sent to them.",
  NOT_CHANGED: "Nothing was changed. Your role may not allow this, or it was removed meanwhile.",
  PLAN_ENDED: "Your plan's end date has passed, so it can't be continued here. Nothing was changed.",
  // the failed payment stop (sql/zella_payment_stop_writes.sql, D-124)
  PAYMENT_REQUIRED: "The Zella Voice plan payment failed, so nothing can be added or changed until it is paid. Nothing was saved. The owner can pay on the Billing page.",
  FALLBACK_NUMBER_REQUIRED: "Your business needs a fallback number, a phone a person answers when your AI receptionist can't take a call. Ask Zella Voice support to add it, then try again. Nothing was changed.",
  // a fallback number is never a Zella Voice number (sql/zella_fallback_number_required.sql, D-273)
  FALLBACK_LOOPS: "That's a Zella Voice number, so it can't be your fallback number: calls sent there would come straight back. Use a phone a person answers, like your mobile or the front desk. Nothing was saved.",
  // a team member's details (sql/zella_team_save_rules.sql, D-308): the same rule for Create Business and the CRM
  STAFF_NAME_REQUIRED: "Enter the person's name. Nothing was saved.",
  STAFF_NAME_TOO_LONG: "Use a name of up to 120 characters. Nothing was saved.",
  STAFF_ROLE_TOO_LONG: "Use a role of up to 80 characters. Nothing was saved.",
  STAFF_PHONE_NOT_US: "Enter a US phone number with its area code, or leave it empty. Nothing was saved.",
  STAFF_EMAIL_INVALID: "Enter an email address like name@business.com, or leave it empty. Nothing was saved.",
};

// An update or delete that row-level security refuses comes back with no error and no rows changed. Ask for the
// changed rows and report "none" as a refusal, so the screen never says it saved when it didn't.
export async function changed(query) {
  const result = await query.select("id");
  if (!result.error && Array.isArray(result.data) && result.data.length === 0) return { ...result, error: { message: "NOT_CHANGED" } };
  return result;
}
export const friendly = (error) => {
  const message = error?.message ?? String(error);
  if (/does not exist|schema cache|Could not find the/i.test(message)) return NEEDS_UPDATE;
  if (authErrorIs(error, "sessionEnded")) return CODES.NOT_SIGNED_IN;
  if (/failed to fetch|network|load failed/i.test(message)) return "Couldn't reach Zella Voice. Check your internet connection and try again.";
  if (CODES[message.trim()]) return CODES[message.trim()];
  // an internal code no screen explains yet: say what happened and keep the code for support
  if (/^[A-Z][A-Z0-9_]{2,}$/.test(message.trim())) return `That didn't work. Try again, or contact Zella Voice support if it keeps happening. Reference: ${message.trim()}.`;
  // the database's or the API's own technical sentence ("JSON object requested, multiple (or no) rows returned",
  // "duplicate key value violates unique constraint") is never shown: plain words, the code kept for support (UX-1).
  // Zella Voice's own refusals are codes ("NOT_ALLOWED", "BAD_FIELD:Name") or plain raises (P0001): those pass as before.
  // the database refusing this role (row security on a write, or no permission at all): said as that, in the words
  // Settings already uses (settings/crm/settingsApi.js), not as a reference number
  if (/row-level security/i.test(message)) return "Your role can't change this. Ask an owner or admin.";
  if (/^permission denied\b/i.test(message.trim())) return "Your role doesn't allow this. Ask an owner or admin.";
  const code = String(error?.code ?? "");
  if (/^(PGRST\d+|(?!P000)[0-9A-Z]{5})$/.test(code) && !/^[A-Z][A-Z0-9_]{2,}(:|$)/.test(message.trim())) return `That didn't work. Try again, or contact Zella Voice support if it keeps happening. Reference: ${code}.`;
  return message;
};

// Check a person in (they have arrived) or undo it.
export function setCheckIn(appointmentId, checkedIn) {
  return changed(supabase.from("appointments")
    .update({ checked_in_at: checkedIn ? new Date().toISOString() : null, updated_at: new Date().toISOString() })
    .eq("id", appointmentId));
}

/* ---------- Team availability ---------- */
export const DAYS = [["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"], ["thu", "Thursday"], ["fri", "Friday"], ["sat", "Saturday"], ["sun", "Sunday"]];
export const DAY_KEYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];

export function defaultHours() {
  const hours = {};
  for (const [key] of DAYS) {
    const weekday = !["sat", "sun"].includes(key);
    hours[key] = { on: weekday, start: "09:00", end: "17:00", break_start: "", break_end: "" };
  }
  return hours;
}

// Minutes since midnight and weekday key for an instant in the business's zone.
function zonedClock(date, timeZone) {
  const parts = new Intl.DateTimeFormat("en-US", { timeZone, weekday: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).formatToParts(date);
  const get = (type) => parts.find((p) => p.type === type)?.value;
  return { day: get("weekday").slice(0, 3).toLowerCase(), minutes: Number(get("hour")) * 60 + Number(get("minute")) };
}

const toMinutes = (t) => (t ? Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5)) : null);

// Is this team member available at a moment? Looks at weekly hours, the daily
// break, and any blocked time (time off) for them or for the whole business.
export function availabilityAt(member, blocks, date, timeZone) {
  const hours = member.working_hours && Object.keys(member.working_hours).length ? member.working_hours : null;
  const t = date.getTime();
  const block = (blocks ?? []).find((b) =>
    blockCovers(b, member.id) && new Date(b.start_time).getTime() <= t && new Date(b.end_time).getTime() > t);
  if (block) return { state: "off", label: `${block.title}${block.all_day ? "" : ` until ${formatClock(block.end_time, timeZone)}`}`, block };
  if (!hours) return { state: "available", label: "Available" };
  const { day, minutes } = zonedClock(date, timeZone);
  const d = hours[day];
  if (!d?.on) return { state: "off", label: "Not working today" };
  const start = toMinutes(d.start);
  const end = toMinutes(d.end);
  if (start != null && minutes < start) return { state: "off", label: `Starts at ${formatHM(d.start)}` };
  if (end != null && minutes >= end) return { state: "off", label: "Finished for today" };
  const bs = toMinutes(d.break_start);
  const be = toMinutes(d.break_end);
  if (bs != null && be != null && minutes >= bs && minutes < be) return { state: "break", label: `On break until ${formatHM(d.break_end)}` };
  return { state: "available", label: "Available" };
}

function formatHM(value) {
  const h = Number(value.slice(0, 2));
  return `${((h + 11) % 12) + 1}:${value.slice(3, 5)} ${h < 12 ? "AM" : "PM"}`;
}
function formatClock(value, timeZone) {
  return new Date(value).toLocaleTimeString("en-US", { timeZone, hour: "numeric", minute: "2-digit" });
}

// Why a booking can't go ahead, or null if the slot is free for that person.
export function findConflict({ staff, blocks, start, end, staffId, timeZone, resourceIds }) {
  // a room, chair or bay the booking uses that is blocked then (in the past it only warns: past visits never clash)
  const uses = new Set(resourceIds ?? []);
  const resourceBlock = uses.size ? (blocks ?? []).find((b) => b.resource_id && uses.has(b.resource_id) && new Date(b.start_time) < end && new Date(b.end_time) > start) : null;
  if (resourceBlock) return `This room or equipment is unavailable at this time (${resourceBlock.title}).`;
  const overlap = (blocks ?? []).find((b) =>
    blockCovers(b, staffId) && new Date(b.start_time) < end && new Date(b.end_time) > start);
  if (overlap) {
    const who = overlap.staff_id ? (staff ?? []).find((m) => m.id === overlap.staff_id)?.name ?? "This team member" : "The business";
    return `${who} is unavailable at this time (${overlap.title}).`;
  }
  const member = (staff ?? []).find((m) => m.id === staffId);
  if (member) {
    for (const probe of [start, new Date(end.getTime() - 60000)]) {
      const a = availabilityAt(member, [], probe, timeZone);
      if (a.state !== "available") return a.state === "break" ? `${member.name} is on a break at this time.` : `This time is outside ${member.name}'s working hours.`;
    }
  }
  return null;
}

// After someone is marked a no-show: say what Zella Voice will do next. The
// follow-up is queued by the database only when the "No show follow up"
// automation is live, so this reports what is really going to happen.
export async function noShowNotice(appointmentId, who, timeZone) {
  const base = `${who} marked no show.`;
  const { data, error } = await supabase
    .from("followup_tasks")
    .select("due_at, channel")
    .eq("appointment_id", appointmentId)
    .eq("kind", "no_show_follow_up")
    .eq("status", "pending")
    .limit(1);
  if (error || !data?.length) return base;
  const due = new Date(data[0].due_at);
  const sameDay = due.toLocaleDateString("en-US", { timeZone }) === new Date().toLocaleDateString("en-US", { timeZone });
  const when = `${sameDay ? "" : `${due.toLocaleDateString("en-US", { timeZone, weekday: "short" })} `}${due.toLocaleTimeString("en-US", { timeZone, hour: "numeric", minute: "2-digit" })}`;
  return `${base} Zella Voice will ${data[0].channel === "sms" ? "text" : "call"} around ${when} to offer a new time.`;
}

// Plain-language messages for the workflow functions' error codes.
const CODE_MESSAGES = {
  NOT_ALLOWED: "You don't have access to do that.",
  SLOT_TAKEN: "That time is no longer free. Pick another time.",
  BAD_TIME: "Times need to start on a 5 minute mark, like 10:00 or 10:05.",
  ALREADY_CLOSED: "This is already closed.",
  ALREADY_RESOLVED: "This was already handled.",
  ALREADY_CONFIRMED: "This booking is already confirmed.",
  REASON_REQUIRED: "Say why it was lost.",
  EMPTY_TITLE: "Give it a short title.",
  NO_CONTACT: "Add a phone number or email.",
  BAD_EMAIL: "That email doesn't look right.",
  NOT_VALID: "This version needs to pass the checks before it can go live.",
  NOT_A_MEMBER: "That person isn't on your team.",
  NOT_RESCHEDULABLE: "This appointment can't be moved.",
  BUSINESS_NOT_AVAILABLE: "This workspace is paused, so this can't be changed right now.",
  NOT_FOUND: "That item is no longer there. Refresh the page and try again.",
};
export function explain(error) {
  const text = error?.message ?? String(error ?? "");
  let m;
  if ((m = text.match(/FIELD_REQUIRED:([^\n]+)/))) return `Add ${m[1].trim().toLowerCase()} to continue.`;
  if ((m = text.match(/BAD_FIELD:([^\n]+)/))) return `Check "${m[1].trim()}". It isn't in the right format.`;
  if (text.includes("DUPLICATE:")) return "This looks like a record you already have.";
  if ((m = text.match(/BAD_LINK:([^\n]+)/))) return `Choose "${m[1].trim()}" again. It must be one of this business's own records that isn't archived.`;
  if (text.includes("ASSIGN_NOT_ALLOWED")) return "Only an owner, admin or manager can assign work. Nothing was saved.";
  if (text.includes("NOT_YOURS")) return "This is assigned to someone else, or to nobody yet. Only the person it's assigned to, or an owner, admin or manager, can change it. Nothing was saved.";
  if (text.includes("PRIVATE_ACCESS_GRANT")) return "Only an owner, admin or manager can give someone access to private details. Ask one of them to assign this, link it, change its date or reopen it. Nothing was saved.";
  if ((m = text.match(/NOT_ALLOWED:([^\n]+)/))) return `Only owners, admins and managers can change "${m[1].trim()}".`;
  if (text.includes("PARTY_SIZE_REQUIRED")) return "Enter how many people the reservation is for: it decides which table they get.";
  if (/SLOT_TAKEN/.test(text) && /no table for|those tables/.test(String(error?.details ?? ""))) return "No table that seats this party is free then. Pick another time, or add them to the waitlist.";
  if (/\bFULL\b/.test(text)) return "That's full. There's no waitlist for it.";
  if ((m = text.match(/CAPABILITY_OFF:(\w+)/))) return "Your business has this switched off. An owner or admin can turn it on in Settings, Business capabilities.";
  if (text.includes("STATUS_IN_USE")) return "Some records still use a status you removed. Move them first, or keep the status.";
  if ((m = text.match(/FIELD_REMOVED:([^\n]+)/))) return `"${m[1].trim()}" can't be removed because it may hold information. Hide it from the table instead.`;
  if ((m = text.match(/FIELD_LOCKED:([^\n]+)/))) return `The type of "${m[1].trim()}" can't change once it exists.`;
  const code = Object.keys(CODE_MESSAGES).find((c) => text.includes(c));
  return code ? CODE_MESSAGES[code] : friendly(error);
}
