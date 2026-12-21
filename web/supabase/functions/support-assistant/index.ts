// Zella Voice - the Zella Voice assistant in the Help chat (D-341, ARCHITECTURE §10.22).
//   POST {}   a signed in person whose open chat has a question for the assistant (zella_support_chat_send said
//             answer: true). The database finds their own chat; nothing here names a chat or a business.
// Steps: who is asking (their sign-in), a rate limit per person, the claim (zella_support_assistant_claim: their last
// messages, their own sign-up step and status, the model from support_chat_ai_model, a 60 second lease), the AI
// provider's Messages API with the published help articles that fit the question (the database's library, managed in
// the admin dashboard; library.ts from docs/help only when none is published), then the report
// (zella_support_assistant_report), which the database checks again (buttons, card numbers, the lease, a person who
// joined meanwhile). Billing problems and card numbers are handed to the team before the model is asked (logic.ts).
// The key is the function secret ANTHROPIC_API_KEY, never logged or returned; the model is never named here (AI-19).
// Answers { ok: true, state } where state is saved | handed_over | nothing | busy | not_available | stale, or an error.
//   POST { mode: "test", question, source: "published" | "draft", step? }   the admin dashboard's Help assistant page,
//             Test tab (D-346): an admin with support.manage asks a question against the published articles, or with
//             their drafts. The database checks the admin with their own sign-in, hides card numbers and writes the
//             audit row (zella_admin_assistant_test_begin); nothing is stored as a chat and no business or person's data
//             is read. Rate limited per admin. Answers { ok: true, mode: "test", outcome, articles, called }.
// verify_jwt is off (config.toml), like the other functions that check the caller through the database.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { withCors } from "../_shared/cors.ts";
import { checkLimits } from "../_shared/rate_limit.ts";
import { libraryArticles, mustHandOver, parseAnswer, pickArticles, systemPrompt, turns, type Article, type ChatMessage, type Context, type Outcome } from "./logic.ts";

export const PERSON_LIMIT = { max: 30, seconds: 600 };
export const TEST_LIMIT = { max: 20, seconds: 600 };   // the Test tab: each one is a real AI call
const TIMEOUT_MS = 10_000, PROVIDER_TIMEOUT_MS = 25_000;   // BE-3
export const PROVIDER_URL = "https://api.anthropic.com/v1/messages";

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const tryAgain = () => json({ ok: false, error: "try_again" }, 503);

export async function handle(req: Request): Promise<Response> {
  try { return await route(req); } catch { return tryAgain(); }   // a timeout or a failed call is "try again", never a 500
}

async function route(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const base = Deno.env.get("SUPABASE_URL"), server = Deno.env.get("ZELLA_SERVER_SECRET_KEY"), anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (!base || !server || !anon) return json({ ok: false, error: "not_configured" }, 503);
  const auth = req.headers.get("authorization") ?? "";
  if (!/^Bearer\s+\S+/i.test(auth) || auth.includes(server)) return json({ ok: false, error: "sign_in_required" }, 401);
  const asServer = { apikey: server, Authorization: `Bearer ${server}` };
  const rpc = (fn: string, args: unknown) => fetch(`${base}/rest/v1/rpc/${fn}`, {
    method: "POST", headers: { "Content-Type": "application/json", ...asServer }, body: JSON.stringify(args), signal: AbortSignal.timeout(TIMEOUT_MS) });

  const who = await fetch(`${base}/auth/v1/user`, { headers: { apikey: anon, Authorization: auth }, signal: AbortSignal.timeout(TIMEOUT_MS) });
  if (!who.ok) return who.status >= 500 ? tryAgain() : json({ ok: false, error: "sign_in_required" }, 401);
  const user = await who.json().catch(() => null);
  if (!user || typeof user.id !== "string" || !/^[0-9a-f-]{36}$/i.test(user.id)) return json({ ok: false, error: "sign_in_required" }, 401);

  const input = await req.json().catch(() => null);
  if (input && typeof input === "object" && (input as { mode?: unknown }).mode === "test") {
    return await test(input as Record<string, unknown>, String(user.id).toLowerCase(), { base, server, anon, auth });
  }

  const limit = await checkLimits(base, server, [[`support_assistant:${user.id.toLowerCase()}`, PERSON_LIMIT.max, PERSON_LIMIT.seconds]]);
  if (limit === "unavailable") return tryAgain();
  if (limit === "limited") return json({ ok: false, error: "rate_limited" }, 429);

  const claimRes = await rpc("zella_support_assistant_claim", { p_user_id: user.id });
  if (!claimRes.ok) return tryAgain();
  const claim = await claimRes.json().catch(() => null);
  if (!claim || typeof claim !== "object") return tryAgain();
  if (claim.state !== "claimed") return json({ ok: true, state: String(claim.state ?? "nothing") }, 200);

  const messages: ChatMessage[] = Array.isArray(claim.messages) ? claim.messages : [];
  const ctx: Context = claim.context && typeof claim.context === "object" ? claim.context : {};
  const outcome = await answer(messages, ctx, String(claim.model ?? ""), libraryArticles(claim.articles));
  const rep = await rpc("zella_support_assistant_report", { p_chat_id: claim.chat_id, p_token: claim.token, p_outcome: outcome });
  if (!rep.ok) return tryAgain();
  const done = await rep.json().catch(() => null);
  return json({ ok: true, state: String(done?.state ?? "saved") }, 200);
}

// the latest question: handed over by the rules, else asked of the model
export async function answer(messages: ChatMessage[], ctx: Context, model: string, library: Article[] = libraryArticles(null)): Promise<Outcome> {
  const last = [...messages].reverse().find((m) => m.kind === "customer");
  const rule = last ? mustHandOver(String(last.body ?? "")) : null;
  if (rule) return { kind: "handover", reason: rule };
  // only the articles that fit this question (D-343); the person's own sign-up only (D-344)
  return await ask(messages, ctx, model, pickArticles(library, String(last?.body ?? ""), ctx.step));
}

// one call to the provider with the articles already picked; no key or no model is "not set up", never a guess
async function ask(messages: ChatMessage[], ctx: Context, model: string, articles: Article[]): Promise<Outcome> {
  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key || !model) return { kind: "failed", why: "not_configured" };
  const conversation = turns(messages, ctx);
  if (!conversation.length) return { kind: "failed", why: "nothing_to_answer" };
  let res: Response;
  try {
    res = await fetch(PROVIDER_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-api-key": key, "anthropic-version": "2023-06-01" },
      body: JSON.stringify({ model, max_tokens: 600, system: systemPrompt(ctx, articles), messages: conversation }),
      signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
    });
  } catch {
    return { kind: "failed", why: "provider_unreachable" };
  }
  if (!res.ok) { console.error("support assistant: provider answered", res.status); return { kind: "failed", why: `provider_${res.status}` }; }
  return parseAnswer(await res.json().catch(() => null));
}

type TestArticle = Article & { state?: string };
const TEST_STEPS = ["account", "consent", "business", "teach", "voice", "plan", "review", "pay", "setup", "waiting"];

// The Test tab (D-346): the admin's own sign-in reaches the database, which checks support.manage, hides card numbers
// and writes the audit row; then the same rules and the same provider call as a chat, with no business at all.
async function test(input: Record<string, unknown>, userId: string, env: { base: string; server: string; anon: string; auth: string }): Promise<Response> {
  const question = typeof input.question === "string" ? input.question : "";
  // CodeAnt on #931 (5006254246): an unknown source or step is refused, never coerced, so nothing is begun (no audit
  // row, no AI call). Missing means the defaults: published, and no step.
  const source = input.source === undefined || input.source === null ? "published" : input.source;
  const step = input.step === undefined || input.step === null ? null : input.step;
  if (source !== "published" && source !== "draft") return json({ ok: false, error: "bad_test" }, 400);
  if (step !== null && (typeof step !== "string" || !TEST_STEPS.includes(step))) return json({ ok: false, error: "bad_test" }, 400);
  if (!question.trim() || question.length > 500) return json({ ok: false, error: "bad_test" }, 400);
  const limit = await checkLimits(env.base, env.server, [[`support_assistant_test:${userId}`, TEST_LIMIT.max, TEST_LIMIT.seconds]]);
  if (limit === "unavailable") return tryAgain();
  if (limit === "limited") return json({ ok: false, error: "rate_limited" }, 429);
  const begin = await fetch(`${env.base}/rest/v1/rpc/zella_admin_assistant_test_begin`, {
    method: "POST", headers: { "Content-Type": "application/json", apikey: env.anon, Authorization: env.auth },
    body: JSON.stringify({ p_question: question, p_source: source, p_step: step }), signal: AbortSignal.timeout(TIMEOUT_MS) });
  if (!begin.ok) {
    const err = await begin.json().catch(() => null);
    const msg = String((err as { message?: unknown } | null)?.message ?? "");
    if (msg.startsWith("NOT_ALLOWED") || begin.status === 401 || begin.status === 403) return json({ ok: false, error: "not_allowed" }, 403);
    if (msg.startsWith("BAD_TEST")) return json({ ok: false, error: "bad_test" }, 400);
    return tryAgain();
  }
  const data = await begin.json().catch(() => null) as { question?: unknown; card_masked?: unknown; model?: unknown; articles?: unknown } | null;
  if (!data || typeof data.question !== "string") return tryAgain();
  const masked = data.question;
  const used = (list: TestArticle[]) => list.map((a) => ({ slug: a.slug, title: a.title, state: a.state === "draft" ? "draft" : "published" }));
  // the rules first, as in a chat: a card number or a billing problem never reaches the provider
  const rule = data.card_masked === true ? "critical_security" : mustHandOver(masked);
  if (rule) return json({ ok: true, mode: "test", outcome: { kind: "handover", reason: rule }, articles: [], called: false }, 200);
  const library: TestArticle[] = Array.isArray(data.articles) ? (data.articles as TestArticle[]).filter((a) => a && typeof a.title === "string" && typeof a.body === "string") : [];
  const picked = pickArticles(library, masked, step) as TestArticle[];
  const model = typeof data.model === "string" ? data.model : "";
  const ready = Boolean(Deno.env.get("ANTHROPIC_API_KEY")) && Boolean(model);
  const outcome = await ask([{ kind: "customer", body: masked }], { step }, model, picked);
  return json({ ok: true, mode: "test", outcome, articles: used(picked), called: ready }, 200);
}

if (import.meta.main) Deno.serve(withCors(handle));
