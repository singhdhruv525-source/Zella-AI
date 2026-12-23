// Zella Voice - what a log line may say about an error (PRV-7, BE-7): only its stable fields, a code (PostgREST,
// Postgres or Auth), a name (Error class or Auth error type) and an HTTP status. Never the message, details or hint:
// those can quote row values such as an email address or a phone number. Anything else logs as "unknown".
const WORD = /^[A-Za-z0-9_.-]{1,40}$/;

export function errorTag(error: unknown): string {
  if (!error || typeof error !== "object") return "unknown";
  const e = error as { code?: unknown; name?: unknown; status?: unknown };
  const parts: string[] = [];
  if (typeof e.code === "string" && WORD.test(e.code)) parts.push(`code=${e.code}`);
  if (typeof e.name === "string" && WORD.test(e.name)) parts.push(`name=${e.name}`);
  if (typeof e.status === "number" && Number.isInteger(e.status)) parts.push(`status=${e.status}`);
  return parts.length ? parts.join(" ") : "unknown";
}
