// The one way a booking, a move or a blocked time is saved from the CRM. The database decides (NN-6): it takes the business's booking lock and
// refuses a time that is taken, a room or a table that is full. What it doesn't refuse (a break, a day off, a blocked time) is asked first.
import { changed, explain, findConflict, friendly } from "../BusinessShared";
import { formatTime } from "../businessTime";
import { formatInstant } from "../lib/time";
import { resourceRefusal, scheduleError } from "../schedulingLogic";
import { supabase } from "../supabase";

export const TAKEN = "This time overlaps another booking or its buffer time. Choose another time.";
const NOT_CHECKED = "Couldn't check for blocked times, so nothing was saved. Try again.";

// { refused }: can't be. { ask }: they may still say yes.
async function check({ workspace, staff, start, end, staffId, resourceIds }) {
  const { data, error } = await supabase.from("blocked_times").select("title, start_time, end_time, staff_id, resource_id").eq("business_id", workspace.id).lt("start_time", end.toISOString()).gt("end_time", start.toISOString());
  if (error || !data) return { refused: NOT_CHECKED };   // a failed check is never "no conflicts"
  const refused = resourceRefusal({ blocks: data, start, end, resourceIds });
  if (refused) return { refused };
  const ask = findConflict({ staff, blocks: data, start, end, staffId, timeZone: workspace.timezone, resourceIds });
  return ask ? { ask } : {};
}
// taken: the database said no; overlap: this business's owner lets the team book over another booking (AA17), so it may be asked
function sayTaken(error, overlap) {
  const text = error.message ?? "", detail = String(error.details ?? "");
  if (/SLOT_TAKEN/.test(text)) {
    if (/resource|booked, full or blocked|crew/.test(detail)) return { refused: scheduleError(error) };
    if (/table/.test(detail)) return { refused: explain(error) };
    return overlap ? { ask: `${TAKEN.split(". ")[0]}.`, taken: true } : { refused: TAKEN };
  }
  if (/RECORD_OTHER_CUSTOMER/.test(text)) return { refused: "This record belongs to another person. Choose a different record." };
  if (/BAD_RECORD/.test(text)) return { refused: "This record can't be used for a booking. Choose a different record." };
  return { refused: /PARTY_SIZE_REQUIRED/.test(text) ? explain(error) : friendly(error) };
}

// yes: they said yes to what was asked. over: they said yes to booking over another booking.
export async function saveBooking({ workspace, staff, row, yes = false, over = false, overlap = false }) {
  const start = new Date(row.start_time), end = new Date(row.end_time);
  if (!yes) { const said = await check({ workspace, staff, start, end, staffId: row.staff_id ?? "", resourceIds: row.resource_ids }); if (said.refused || said.ask) return said; }
  const { data, error } = await supabase.from("appointments").insert({ business_id: workspace.id, timezone: workspace.timezone, status: "scheduled", ...row, ...(over ? { metadata: { allow_overlap: true } } : {}) }).select("id").single();
  return error ? sayTaken(error, overlap) : { id: data.id };
}

export async function moveBooking({ workspace, staff, booking, start, end, staffId, yes = false, over = false, overlap = false }) {
  const tz = workspace.timezone;
  const said = await check({ workspace, staff, start, end, staffId, resourceIds: booking.resource_ids });
  if (said.refused || (said.ask && !yes)) return said;   // a blocked room is checked again after a yes: a block may be new
  // the row as it is now: its notes and marks are kept
  const { data: now, error: gone } = await supabase.from("appointments").select("description, metadata, staff_id, start_time").eq("business_id", workspace.id).eq("id", booking.id).single();
  if (gone) return { refused: friendly(gone) };
  const note = `Rescheduled from ${formatInstant(now.start_time, tz, { style: "monthDay" })}, ${formatTime(now.start_time, tz)}.`;
  const { error } = await changed(supabase.from("appointments").update({
    start_time: start.toISOString(), end_time: end.toISOString(), status: "scheduled", checked_in_at: null,
    ...((staffId || null) !== (now.staff_id ?? null) ? { staff_id: staffId || null } : {}),
    description: now.description ? `${now.description}\n${note}` : note,
    ...(over ? { metadata: { ...(now.metadata ?? {}), allow_overlap: true } } : {}), updated_at: new Date().toISOString(),
  }).eq("business_id", workspace.id).eq("id", booking.id));
  return error ? sayTaken(error, overlap) : { id: booking.id };
}
