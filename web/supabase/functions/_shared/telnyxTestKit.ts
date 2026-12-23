// Test only: a fake Telnyx and Vapi that keep state, answering as Telnyx's documentation says (read 22 Dec 2026,
// developers.telnyx.com: create a number order, list number orders, list phone numbers, API retries). Above all it does
// NOT deduplicate: POST /number_orders declares no idempotency key, so two POSTs make two orders. And a stand in for the
// database's purchase attempts (sql/zella_signup_provision.sql 7e; the SQL itself is tested by
// tests/signup_provision/run.sh) with a clock the test moves. No provider and no database is reached.
import { ProviderLost, type Send, type SendResult } from "./telnyxNumbers.ts";

type Json = Record<string, unknown>;
export type FakeOrder = { id: string; customer_reference: string | null; status: string; phone_numbers: Json[]; hiddenFor: number };

export function fakeTelnyx(o: {
  // what happens to each POST /number_orders, in turn (the last one repeats): answered; made but the answer lost; lost
  // before it reached Telnyx; made and still pending; a refusal or a server error with a body
  posts?: ("ok" | "made_then_lost" | "lost" | "pending" | { status: number; code: string; detail?: string; made?: boolean })[];
  hiddenFor?: number;               // a made order shows up only after this many lookups
  lookup?: "ok" | "fails" | "lost" | "ignores_filter";
  account?: Json[];                 // numbers already on the account
  vapi?: "ok" | "lost";
  crash?: () => void;               // runs after a POST was made, before its answer is given back
} = {}) {
  const orders: FakeOrder[] = [], calls: string[] = [], bodies: Json[] = [], vapiNumbers: Json[] = [];
  let posts = 0;
  const ok = (body: unknown, status = 200): SendResult => ({ ok: status < 300, status, body: body as Json, unreadable: false });
  const send: Send = (which, path, init) => {
    const method = init?.method ?? "GET", [p, query] = path.split("?"), q = new URLSearchParams(query ?? "");
    calls.push(`${which} ${method} ${p}`);
    return Promise.resolve().then(() => {
      if (which === "vapi") {
        if (o.vapi === "lost" && method === "POST") throw new ProviderLost("Vapi didn't answer (TimeoutError)");
        if (method === "GET") return ok(vapiNumbers);
        const b = JSON.parse(String(init?.body)); const n = { id: `vapi-${vapiNumbers.length + 1}`, provider: "telnyx", number: b.number };
        vapiNumbers.push(n); return ok(n, 201);
      }
      if (p === "/number_orders" && method === "POST") {
        const b = JSON.parse(String(init?.body)) as Json; bodies.push(b);
        const how = (o.posts ?? ["ok"])[Math.min(posts, (o.posts ?? ["ok"]).length - 1)]; posts++;
        const make = (status: string) => {
          const order: FakeOrder = { id: `ord-${orders.length + 1}`, customer_reference: (b.customer_reference as string) ?? null, status, hiddenFor: o.hiddenFor ?? 0,
            phone_numbers: (b.phone_numbers as Json[]).map((n) => ({ id: `num-${orders.length + 1}`, record_type: "number_order_phone_number", phone_number: n.phone_number, status })) };
          orders.push(order); return order;
        };
        if (typeof how === "object") {
          if (how.made) make("success");
          return ok({ errors: [{ code: how.code, title: "Error", detail: how.detail ?? "No." }] }, how.status);
        }
        if (how === "lost") throw new ProviderLost("Telnyx didn't answer (TimeoutError)");
        const order = make(how === "pending" ? "pending" : "success");
        o.crash?.();
        if (how === "made_then_lost") throw new ProviderLost("Telnyx didn't answer (TimeoutError)");
        return ok({ data: { ...order, hiddenFor: undefined } });
      }
      if (o.lookup === "lost") throw new ProviderLost("Telnyx didn't answer (TimeoutError)");
      if (o.lookup === "fails") return ok({ errors: [{ code: "10007", title: "Unexpected error" }] }, 500);
      if (p === "/number_orders") {
        const ref = q.get("filter[customer_reference]");
        const all = orders.filter((x) => { if (x.hiddenFor > 0) { x.hiddenFor--; return false; } return true; });
        const data = o.lookup === "ignores_filter" ? [{ id: "someone-elses", customer_reference: "other", status: "success", phone_numbers: [] }] : all.filter((x) => x.customer_reference === ref);
        return ok({ data, meta: { total_pages: 1, total_results: data.length, page_number: 1, page_size: 250 } });
      }
      if (p === "/phone_numbers") {
        const digits = q.get("filter[phone_number]") ?? "";
        const data = (o.account ?? []).filter((n) => String(n.phone_number).replace(/\D/g, "") === digits);
        return ok({ data, meta: { total_pages: 1, total_results: data.length } });
      }
      return ok({ errors: [{ code: "10005", title: "Resource not found" }] }, 404);
    });
  };
  return { send, orders, calls, bodies, vapiNumbers, set: (more: Partial<typeof o>) => Object.assign(o, more),
    posted: () => calls.filter((c) => c === "telnyx POST /number_orders").length };
}

// the attempts as the database keeps them; `order` is one approved purchase already claimed ('placing')
export function fakeAttempts(order: Json) {
  const st = { now: 0, order: { status: "placing", decided_by: "owner-1", ...order } as Json, alerts: 0,
    a: null as null | { sends: number; sent: number; absences: number; failures: number; checks: number; next: number; token: string | null; lease: number; seen: string | null } };
  const calls: [string, Json][] = [];
  const min = 60;
  const rpc = (fn: string, args: Json): Promise<unknown> => {
    calls.push([fn, args]);
    return Promise.resolve().then(() => {
      const a = st.a;
      if (fn === "zella_number_order_attempt_start") {
        if (st.order.status !== "placing") throw new Error("NOT_PLACING");
        if (a) return { send: false };
        st.a = { sends: 1, sent: st.now, absences: 0, failures: 0, checks: 0, next: st.now + 2 * min, token: null, lease: 0, seen: null };
        return { send: true };
      }
      if (fn === "zella_number_order_attempt_unresolved") { a!.next = st.now + min; a!.seen = (args.p_order_id as string) ?? a!.seen; return { ...st.order, error: args.p_error }; }
      if (fn === "zella_number_order_check_claim") {
        if (!a || st.order.status !== "placing" || a.next > st.now || a.lease > st.now) return [];
        a.token = `tok-${st.now}`; a.lease = st.now + 3 * min;
        return [{ order: st.order, token: a.token, sends: a.sends }];
      }
      if (fn === "zella_number_order_check_result") {
        if (!a || args.p_token !== a.token) throw new Error("CLAIM_LOST");
        a.token = null; a.lease = 0; a.checks++; const r = args.p_result;
        a.seen = (args.p_order_id as string) ?? a.seen;
        const stop = () => { if (!st.alerts) st.alerts = 1; return { next: "stop", error: "Stopped" }; };
        if (r === "unclear") return stop();
        if (r === "lookup_failed") { a.absences = 0; a.failures++; a.next = st.now + min; return a.failures >= 3 ? stop() : { next: "wait" }; }
        a.failures = 0; a.next = st.now + 5 * min;
        if (r === "pending") return st.now - a.sent > 120 * min ? stop() : { next: "wait" };
        if (a.seen) return stop();
        a.absences++;
        if (a.absences < 4 || st.now - a.sent < 30 * min) return { next: "wait" };
        if (a.sends >= 2) return stop();
        Object.assign(a, { sends: 2, sent: st.now, absences: 0, next: st.now + 2 * min });
        return { next: "send" };
      }
      if (fn === "zella_number_order_settle" || fn === "zella_signup_number_place_finish" || fn === "zella_number_order_finish") {
        if (st.order.status !== "placing") throw new Error("NOT_PLACING");
        Object.assign(st.order, { status: args.p_outcome, provider_order_id: args.p_order_id, provider_number_id: args.p_number_id, vapi_phone_number_id: args.p_vapi_id, error: args.p_error });
        return st.order;
      }
      return [];
    });
  };
  return { rpc, calls, st };
}
