// Reads a request body as text, but never more than `max` bytes: a declared Content-Length over the limit is refused
// before reading, and a streamed body is cut off as soon as it passes the limit (no trusted Content-Length needed).
// Returns null when the body is too large. With `ms`, a body still arriving after that many milliseconds is given up
// (the stream is cancelled and the call throws), so a slow sender can't hold the function open (SEC-12).
export async function readBodyLimited(req: Request, max: number, ms?: number): Promise<string | null> {
  const declared = Number(req.headers.get("content-length") ?? "");
  if (Number.isFinite(declared) && declared > max) return null;
  if (!req.body) return "";
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  // setTimeout's own return type: a number in Deno's types, a Timeout object in Node's, so both type-check
  let timer: ReturnType<typeof setTimeout> | undefined, timedOut = false;
  const late = ms === undefined ? null : new Promise<never>((_, reject) => {
    timer = setTimeout(() => { timedOut = true; reject(new Error("body_timeout")); reader.cancel().catch(() => {}); }, ms);
  });
  late?.catch(() => {});   // the race below reports it
  try {
    for (;;) {
      const { done, value } = late ? await Promise.race([reader.read(), late]) : await reader.read();
      // cancelling the stream ends it as if it were complete: never return the part read before the limit
      if (timedOut) throw new Error("body_timeout");
      if (done) break;
      size += value.byteLength;
      if (size > max) { await reader.cancel().catch(() => {}); return null; }
      chunks.push(value);
    }
  } finally { if (timer !== undefined) clearTimeout(timer); }
  const all = new Uint8Array(size);
  let at = 0;
  for (const c of chunks) { all.set(c, at); at += c.byteLength; }
  return new TextDecoder().decode(all);
}

// Reads a JSON request body of at most `max` bytes (SEC-12). "too_large" -> answer 413; "bad_json" -> 400.
export type JsonRead = { ok: true; value: unknown } | { ok: false; error: "too_large" | "bad_json" };
export async function readJsonLimited(req: Request, max: number): Promise<JsonRead> {
  let raw: string | null;
  try { raw = await readBodyLimited(req, max); } catch { return { ok: false, error: "bad_json" }; }
  if (raw === null) return { ok: false, error: "too_large" };
  try { return { ok: true, value: JSON.parse(raw) }; } catch { return { ok: false, error: "bad_json" }; }
}

// A JSON object (not an array, null or a scalar), or null.
export function asObject(v: unknown): Record<string, unknown> | null {
  return v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : null;
}
