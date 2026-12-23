// The junk filter in front of the voice endpoint (SEC-12, REL-1, backend check 13 Dec 2026 item 3). The endpoint is
// public and every request used to cost the database a signature check (zella_vapi_authenticate) and, when refused, a
// write (zella_vapi_refusal_record), on the same database that answers calls. This filter needs no database:
//   - a request that carries no Vapi credential at all is refused before any database call;
//   - an address (as Cloudflare reports it) whose requests keep failing the check is refused for the rest of its minute
//     without a database call; with no such address nothing is blocked;
//   - a refusal is recorded at most once per address a minute.
// Only failures count. Requests that pass the check (Vapi's real calls) never count, so they are never limited.
// The counters live in this function instance's memory: a guard against floods, not an exact count, and never a
// reason to let a request through (the database check still decides every request that reaches it).
import type { Json } from "./logic.ts";
import { isIp } from "../_shared/client_ip.ts";

// The address used to block: only the one Cloudflare sets (it overwrites any value the caller sent). Without it the
// address may be a platform hop that Vapi's own requests share, so nothing is blocked (null), only recorded less often.
export function callerAddress(h: Headers): string | null {
  const cf = (h.get("cf-connecting-ip") ?? "").trim();
  return isIp(cf) ? cf.toLowerCase() : null;
}

// The credential Vapi sends: its HMAC pair (x-signature with x-timestamp) or a Bearer token (authorization).
export function hasCredential(h: Json): boolean {
  const s = (k: string) => typeof h[k] === "string" && (h[k] as string).trim() !== "";
  return (s("x-signature") && s("x-timestamp")) || s("authorization");
}

export type RefusalGate = {
  allow(ip: string | null, now: number): boolean;
  // counts a failed request; true when it is the address's first failure this minute (the one to record)
  failed(ip: string | null, now: number): boolean;
  size(): number;
};

export function createRefusalGate({ maxFailures = 30, windowMs = 60_000, maxKeys = 5000 } = {}): RefusalGate {
  const seen = new Map<string, { start: number; n: number }>();
  const keyOf = (ip: string | null) => ip ?? "unknown";
  const current = (ip: string | null, now: number) => {
    const e = seen.get(keyOf(ip));
    return e && now - e.start < windowMs ? e : null;
  };
  return {
    allow(ip, now) {
      if (ip === null) return true;   // an unknown address may be shared with Vapi's real calls: never blocked
      const e = current(ip, now);
      return !e || e.n < maxFailures;
    },
    failed(ip, now) {
      const e = current(ip, now);
      if (e) { e.n++; return false; }
      if (seen.size >= maxKeys) {
        for (const [k, v] of seen) if (now - v.start >= windowMs) seen.delete(k);
        // still full: the new address is not tracked (its request still meets the database check) and not recorded;
        // the counters already kept, blocked addresses included, stay until their minute ends
        if (seen.size >= maxKeys) return false;
      }
      seen.set(keyOf(ip), { start: now, n: 1 });
      return true;
    },
    size: () => seen.size,
  };
}
