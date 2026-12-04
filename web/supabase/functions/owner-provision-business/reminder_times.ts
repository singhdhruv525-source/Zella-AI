// Reminder times an owner may choose (setup wizard and settings), as hours before the appointment.
// At most 3 (owner decision T1, 1 Dec 2026); 15 and 30 minutes stay (T2). The database is the enforcer
// (sql/zella_reminder_times.sql, BAD_FIELD:hours_before); this refuses early with words a person understands.
export const REMINDER_CHOICES = [0.25, 0.5, 1, 2, 4, 24, 48] as const;
export const MAX_REMINDER_TIMES = 3;

export function reminderHours(value: unknown, error: (message: string) => Error): number[] {
  const picked: number[] = [];
  for (const v of Array.isArray(value) ? value.slice(0, 20) : []) {
    const n = typeof v === "number" ? v : typeof v === "string" && v.trim() !== "" ? Number(v) : NaN;
    if ((REMINDER_CHOICES as readonly number[]).includes(n) && !picked.includes(n)) picked.push(n);
  }
  if (picked.length > MAX_REMINDER_TIMES) throw error(`Choose up to ${MAX_REMINDER_TIMES} reminder times`);
  return picked;
}
