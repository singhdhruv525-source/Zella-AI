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
// verify_jwt is off (config.toml), like the other functions that check the caller through the database.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { withCors } from "../_shared/cors.ts";
import { checkLimits } from "../_shared/rate_limit.ts";
import { libraryArticles, mustHandOver, parseAnswer, pickArticles, systemPrompt, turns, type Article, type ChatMessage, type Context, type Outcome } from "./logic.ts";

export const PERSON_LIMIT = { max: 30, seconds: 600 };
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
  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key || !model) return { kind: "failed", why: "not_configured" };
  const conversation = turns(messages, ctx);
  if (!conversation.length) return { kind: "failed", why: "nothing_to_answer" };
  let res: Response;
  try {
    res = await fetch(PROVIDER_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-api-key": key, "anthropic-version": "2023-06-01" },
      // only the articles that fit this question (D-343); the person's own sign-up only (D-344)
      body: JSON.stringify({ model, max_tokens: 600, system: systemPrompt(ctx, pickArticles(library, String(last?.body ?? ""), ctx.step)), messages: conversation }),
      signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
    });
  } catch {
    return { kind: "failed", why: "provider_unreachable" };
  }
  if (!res.ok) { console.error("support assistant: provider answered", res.status); return { kind: "failed", why: `provider_${res.status}` }; }
  return parseAnswer(await res.json().catch(() => null));
}

if (import.meta.main) Deno.serve(withCors(handle));
