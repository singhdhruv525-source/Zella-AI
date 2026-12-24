// Self sign-up screens 1 to 7 (ARCHITECTURE §10.21, D-324, D-333, D-334): the page rules, the words, and the wiring
// read from the source. node --test web/tests/selfSignup.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { publicRoute } from "../src/publicRoute.js";
import { RECEPTIONIST } from "../src/receptionistName.js";
import {
  STEPS, TEACH, cleanContent, cleanWebsite, contentEmpty, decidePage, knownCount, languageList, languageValue, minutesLeft,
  money, nameFromWebsite, nextStep, pathOf, planAddons, planLines, sha256Hex, signupError, stepFromPath, teachSummary,
  yearlySaving, zoneForState,
} from "../src/signup/signupModel.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const files = (dir) => readdirSync(dir).flatMap((f) => { const p = join(dir, f); return statSync(p).isDirectory() ? files(p) : [p]; });
const SRC = new URL("../src/", import.meta.url).pathname;

test("the sign-up addresses open the sign-up, and nothing else does", () => {
  for (const p of ["/signup", "/signup/", "/signup/account", "/signup/consent", "/signup/business", "/signup/teach", "/signup/voice", "/signup/plan", "/signup/review", "/signup/pay"]) {
    assert.equal(publicRoute(p, "app.example.test"), "signup", p);
  }
  for (const p of ["/signup/admin", "/signupx", "/signup/account/x"]) assert.equal(publicRoute(p, "app.example.test"), "unknown", p);
  assert.equal(stepFromPath("/signup/teach/"), "teach");
  assert.equal(stepFromPath("/signup"), "welcome");
  assert.equal(stepFromPath("/app"), null);
  assert.equal(pathOf("voice"), "/signup/voice");
});

test("the steps are the approved order, numbered 1 to 9, with minutes counting down", () => {
  assert.deepEqual(STEPS.map((s) => s.label), ["Account", "Your calls", "Business", `Teach ${RECEPTIONIST}`, "Receptionist", "Plan", "Review", "Payment", "Setup"]);
  const left = STEPS.map((s) => minutesLeft(s.key));
  assert.deepEqual([...left].sort((a, b) => b - a), left);
});

test("self sign-up off: every page is the calm closed page", () => {
  for (const step of ["welcome", "account", "consent", "plan"]) {
    assert.deepEqual(decidePage(step, { signedIn: false, status: { available: false } }), { page: "closed" });
    assert.deepEqual(decidePage(step, { signedIn: true, status: { available: false, application: null } }), { page: "closed" });
  }
  assert.match(src("signup/SignupApp.jsx"), /Signups open soon/);
  assert.match(src("signup/SignupApp.jsx"), /Talk to Zella Voice to get started/);
});

test("resume: the server's furthest step opens, a later step is never skipped to", () => {
  const status = { available: true, application: { status: "business_saved" }, next: "teach" };
  assert.deepEqual(decidePage("plan", { signedIn: true, status }), { page: "teach", redirect: "/signup/teach" });
  assert.deepEqual(decidePage("consent", { signedIn: true, status }), { page: "consent" });
  assert.deepEqual(decidePage("account", { signedIn: true, status }), { page: "teach", redirect: "/signup/teach" });
  assert.deepEqual(decidePage("teach", { signedIn: false, status: { available: true } }), { page: "account", redirect: "/signup/account" });
  assert.deepEqual(decidePage("review", { signedIn: true, status: { available: true, application: null, has_business: true } }), { page: "account", redirect: "/signup/account" });
  assert.equal(nextStep("payment"), "pay");
  assert.equal(nextStep("wait"), "pay");
});

test("refusals are words, never codes", () => {
  assert.match(signupError(new Error("SELF_SIGNUP_OFF")), /aren't open yet/);
  assert.match(signupError(new Error("INDUSTRY_NEEDS_TEAM")), /Talk to Zella Voice/);
  assert.match(signupError(new Error("ADDON_NOT_OFFERED: recordings")), /isn't available on this plan/);
  assert.match(signupError(new Error("something odd")), /try again/i);
  for (const w of [signupError("RATE_LIMITED"), signupError("CONSENT_CHANGED"), signupError("ADMIN_ACCOUNT")]) assert.doesNotMatch(w, /[A-Z]{3,}_[A-Z]/);
});

test("the consent hash is the sha256 of the exact text, the same as the server's", async () => {
  const text = "I understand how Zella Voice answers, records and summarizes my business's calls.";
  assert.equal(await sha256Hex(text), createHash("sha256").update(text, "utf8").digest("hex"));
  const s = src("signup/SignupSteps.jsx");
  assert.match(s, /saveConsent\(kind, version, await sha256Hex\(text\), true\)/);
  assert.match(s, /legalCurrent\("terms"\)/);
});

test("only the sign-up's account step may create an account with an email code", () => {
  const hits = files(SRC).filter((f) => /\.(jsx?|mjs)$/.test(f) && /shouldCreateUser:\s*true/.test(readFileSync(f, "utf8")));
  assert.deepEqual(hits.map((f) => f.slice(SRC.length)), ["signup/signupApi.js"]);
  assert.match(src("signup/signupApi.js"), /emailRedirectTo: `\$\{window\.location\.origin\}\/signup\/account`/);
  assert.match(src("BusinessAuth.jsx"), /shouldCreateUser: false/);
});

test("an existing email is said at once, after the bot check", () => {
  const s = src("signup/SignupAccount.jsx");
  assert.match(s, /This email already has a Zella Voice account/);
  assert.match(s, /Sign in instead/);
  assert.match(s, /emailExists\(email\.trim\(\), t1\)/);
  assert.match(s, /You already use Zella Voice/);
  assert.match(s, /Add another business/);
  assert.match(s, /VITE_TURNSTILE_SITE_KEY/);
});

test("the plan cards come from the server's limits, nothing guessed", () => {
  assert.deepEqual(planLines({ minutes: 600, texts: 800, emails: 2500, users: 5, phone_numbers_included: 1, locations_included: 1, concurrent_calls: 5 }),
    ["600 AI call minutes a month", "800 texts and 2,500 emails a month", "1 phone number and 1 location", "5 team members", "5 calls at the same time"]);
  assert.deepEqual(planLines({ users: "unlimited" }), ["Unlimited team members"]);
  assert.deepEqual(planLines({}), []);
});

test("prices from the server's price list (Review's total is the server's quote: signupAuditFixes.test.mjs)", () => {
  const nova = { tier: "nova", name: "Nova", monthly_cents: 49900, yearly_cents: 499000, setup_cents: 34900,
    addons: [{ code: "rec", name: "Recordings", availability: "price", price_cents: 1900 }, { code: "web", name: "Web leads", availability: "included", price_cents: 0 }] };
  assert.deepEqual(planAddons(nova).included.map((a) => a.code), ["web"]);
  assert.equal(money(88600), "$886");
  assert.equal(money(103247), "$1,032.47");
  assert.equal(yearlySaving([nova]), 17);
});

test("the Teach step: the seven parts, services required, a summary for Review", () => {
  assert.deepEqual(TEACH.map((s) => s.key), ["services", "hours", "service_area", "questions", "emergencies", "transfers", "never_say"]);
  const services = TEACH[0];
  assert.equal(services.required, true);
  assert.equal(contentEmpty(services, { items: [{ name: " ", price: "" }] }), true);
  assert.deepEqual(cleanContent(services, { items: [{ name: " Drain cleaning ", price: "From $149" }, { name: "", price: "" }] }), { items: [{ name: "Drain cleaning", price: "From $149" }] });
  assert.equal(teachSummary(services, { items: [{ name: "A" }, { name: "B" }] }), "2 services");
  assert.equal(teachSummary(TEACH[4], { items: [], then: "Put through to on call" }), "None yet. Put through to on call");
  assert.equal(knownCount({ services: { confirmed: true }, hours: { confirmed: false } }), 1);
  assert.doesNotMatch(src("signup/SignupTeach.jsx"), /CHAT = |made up answer/);   // never a fake answer from the receptionist
  assert.match(src("signup/SignupTeach.jsx"), /Try \{RECEPTIONIST\} after approval/);
});

test("small helpers: website, name, time zone, languages", () => {
  assert.equal(cleanWebsite("https://www.ExamplePipePros.com/about"), "examplepipepros.com");
  assert.equal(cleanWebsite(""), "");
  assert.equal(cleanWebsite("not a site"), null);
  assert.equal(nameFromWebsite("example-pipe-pros.com"), "Example Pipe Pros");
  assert.equal(zoneForState("tx"), "America/Chicago");
  assert.equal(zoneForState("AZ"), "America/Phoenix");
  assert.deepEqual(languageList("en+es"), ["en", "es"]);
  assert.equal(languageValue(["es"]), "es");
});

test("the screens use only the server's applicant functions and the signup-check function", () => {
  const api = src("signup/signupApi.js");
  for (const fn of ["zella_signup_status", "zella_signup_start", "zella_signup_consent", "zella_signup_business_save", "zella_signup_teach_save",
    "zella_signup_voice_save", "zella_signup_plan_choose", "zella_signup_review_confirm"]) assert.match(api, new RegExp(`"${fn}"`));
  assert.match(api, /functions\.invoke\("signup-check"/);
  // never a table read from the browser (the one storage call is the ID photo's one time upload link, step 9)
  assert.doesNotMatch(api.replace('supabase.storage.from("business-documents").uploadToSignedUrl(', ""), /\.from\(/);
  const cfg = readFileSync(new URL("../supabase/config.toml", import.meta.url), "utf8");
  assert.match(cfg, /\[functions\.signup-check\]\nenabled = true\nverify_jwt = false/);
});

test("no dashes or raw codes in the sign-up's screen words", () => {
  for (const f of ["SignupApp.jsx", "SignupWelcome.jsx", "SignupAccount.jsx", "SignupSteps.jsx", "SignupTeach.jsx", "SignupPlan.jsx", "SignupFrame.jsx"]) {
    const s = src(`signup/${f}`);
    assert.doesNotMatch(s, />[^<{]*\s[-\u2014]\s[^<{]*</, f);
  }
});

test("voice preview lines: the owner's order, the business's name, your own words at most 120 characters", async () => {
  const { PREVIEW_LINES, lineText, lineLabel, sampleRequest, cleanCustom, CUSTOM_MAX, CUSTOM_PER_DAY } = await import("../src/settings/voicePreview.js");
  assert.deepEqual(PREVIEW_LINES.map((l) => l.label), ["Answering calls", "Customer service", "Booking", "Sales", "Emergency", "After hours"]);
  assert.equal(lineText("answer", "Example Pipe Pros"), `Thanks for calling Example Pipe Pros, this is ${RECEPTIONIST}. How can I help you today?`);
  assert.match(lineText("sales", ""), /interest in your business\./);
  assert.equal(lineLabel("custom"), "Write your own");
  assert.deepEqual(sampleRequest("sales", ""), { line: "sales" });
  assert.deepEqual(sampleRequest("nonsense", ""), { line: "answer" });
  assert.equal(sampleRequest("custom", "   "), null);
  assert.deepEqual(sampleRequest("custom", "  Hello   there "), { line: "custom", text: "Hello there" });
  assert.equal(cleanCustom("x".repeat(200)).length, CUSTOM_MAX);
  assert.equal(CUSTOM_PER_DAY, 5);
});

test("voice preview: the sixth custom preview is refused in words; the menu is off unless asked for", async () => {
  const { answerToAction, playbackReducer, buttonFor, initialPlayback } = await import("../src/settings/voicePlayback.js");
  const action = answerToAction("v1", { ok: false, error: "custom_limit" }, null);
  assert.equal(action.kind, "custom_limit");
  const s = playbackReducer(playbackReducer(initialPlayback, { type: "press", voiceId: "v1" }), action);
  assert.equal(buttonFor(s, "v1", "Marissa").note, "You've used your 5 custom previews for today.");
  const vs = src("settings/VoiceSelect.jsx");
  assert.match(vs, /\{preview && items\[centre\]/);
  assert.match(vs, /loadSample\(choice\.id, \{ \.\.\.\(request \?\? \{\}\), businessId \}\)/);   // loadSample defaults to loadVoiceSample
  assert.match(vs, /loadSample = loadVoiceSample/);
  for (const f of ["settings/VoicePanel.jsx", "wizard/ReceptionistStep.jsx"]) assert.doesNotMatch(src(f), /preview=\{/, f);   // off there
  assert.match(src("signup/SignupSteps.jsx"), /preview=\{\{ business:/);
  assert.match(src("settings/VoicePreviewMenu.jsx"), /DropdownMenuRadioGroup/);
  assert.match(src("settings/VoicePreviewMenu.jsx"), /Playing your own words is available soon/);
});

test("the receptionist's name and greeting, and the locations choice, are saved (not preview only)", async () => {
  const { defaultGreeting, NAME_MAX, GREETING_MAX } = await import("../src/signup/signupModel.js");
  assert.equal(defaultGreeting("Example Pipe Pros", "Rosa"), "Thanks for calling Example Pipe Pros, this is Rosa. How can I help you today?");
  assert.equal(NAME_MAX, 40); assert.equal(GREETING_MAX, 300);
  assert.match(src("signup/signupApi.js"), /p_name: name, p_greeting: greeting/);
  const steps = src("signup/SignupSteps.jsx");
  assert.match(steps, /saveVoice\(voice, languageList\(lang\), ava\.trim\(\), shownGreeting\.trim\(\)\)/);
  assert.match(steps, /locations: status\?\.application\?\.locations \?\? "one"/);
  assert.match(steps, /saveBusiness\(\{ \.\.\.f, website: site, timezone: zone \}, key\)/);   // f carries locations
  assert.match(signupError("RECEPTIONIST_NAME_REQUIRED"), /name/);
  assert.match(signupError("BAD_LOCATIONS"), /one location or several/);
  const sql = readFileSync(new URL("../../sql/zella_self_signup.sql", import.meta.url), "utf8");
  assert.match(sql, /zella_signup_voice_save\(p_voice_id text, p_languages text\[\], p_name text, p_greeting text\)/);
  assert.match(sql, /'receptionist_name', v_name, 'greeting', v_greeting/);
  assert.match(sql, /'\{locations\}'/);
});

// CodeAnt on #919
test("the bot check: the email check and the code request each get their own fresh token", () => {
  const s = src("signup/SignupAccount.jsx");
  assert.match(s, /const t1 = await freshToken\(bot\)/);
  assert.match(s, /const t2 = await freshToken\(bot\)/);
  assert.match(s, /emailExists\(email\.trim\(\), t1\)/);
  assert.match(s, /sendSignupCode\(email\.trim\(\), t2 \|\| undefined\)/);
  assert.match(s, /turnstile\?\.reset\?\.\(widget\)/, "a used token is replaced by resetting the widget");
  assert.equal((s.match(/<BotCheck control=\{bot\} \/>/g) ?? []).length, 2, "the code screen keeps the check for a new code");
  assert.match(s, /focusKey="code"/, "a new stage moves focus to its heading");
});

test("a failed catalog load says so with Try again, never loads forever", () => {
  const s = src("signup/SignupApp.jsx");
  assert.match(s, /setCatalogProblem\(signupError\(e\)\)/);
  assert.match(s, /We couldn't load this step/);
  assert.match(s, /setCatalogAttempt\(\(n\) => n \+ 1\)/);
});

test("consent: a missing text is an error with Try again; a changed text unticks the boxes", () => {
  const s = src("signup/SignupSteps.jsx");
  assert.match(s, /aren't available right now/);
  assert.match(s, /CONSENT_CHANGED"\) \{ setAgreeLegal\(false\); setAgreeCalls\(false\)/);
  assert.doesNotMatch(s, /Refresh to try again/);
});

test("voice: a saved voice no longer offered is replaced and the owner is told", () => {
  const s = src("signup/SignupSteps.jsx");
  assert.match(s, /isn't offered any more, so we picked/);
});

test("the Teach step: That's right waits for the save, a refused save stays unconfirmed, Continue waits for every save", () => {
  const s = src("signup/SignupTeach.jsx");
  assert.match(s, /const ok = await persist\(section, value\);\s*if \(!ok\) setValues/);
  assert.match(s, /await queue\.current\.idle\(\)/, "Continue waits for every queued save");
  assert.match(s, /anyFailed \? "failed"/, "Saved never hides another part's failure");
  assert.match(s, /Not saved yet: /);
  assert.match(s, /querySelector\("\[data-add\]"\)/, "focus moves after a row is removed");
  assert.equal(signupError(new Error("NOT_SAVED")), "Some parts weren't saved yet. Use Try again, then continue.");
});

test("the hint for a Continue that's off is visible on phones too", () => {
  const s = src("signup/SignupFrame.jsx");
  assert.match(s, /id="zv-step-hint" className="tw:text-sm tw:text-muted-foreground tw:sm:hidden"/);
  assert.match(s, /aria-describedby=\{hint \? "zv-step-hint" : undefined\}/);
});

test("voice preview: the client's line keys are the voice-sample function's keys; a playing card always stops", async () => {
  const { PREVIEW_LINES, sampleRequest } = await import("../src/settings/voicePreview.js");
  assert.deepEqual(PREVIEW_LINES.map((l) => l.key), ["answer", "customer_service", "booking", "sales", "emergency", "after_hours"]);
  assert.deepEqual(sampleRequest("answer", ""), { line: "answer" });
  const v = src("settings/VoiceSelect.jsx");
  assert.match(v, /if \(!choice \|\| \(blocked && !wasMine\)\) return;/);
  assert.match(v, /useState\("answer"\)/);
});

test("changing the preview line or the custom words while a sample loads drops that sample (CodeAnt #919)", () => {
  const v = src("settings/VoiceSelect.jsx");
  // a change of line or words bumps the token, so a sample still on its way finds itself out of date, and stops what plays
  const effect = v.match(/useEffect\(\(\) => \{((?:(?!useEffect).)*?)\}, \[line, ownText\]\)/s);
  assert.ok(effect, "an effect on [line, ownText]");
  assert.match(effect[1], /token\.current \+= 1;/);
  assert.match(effect[1], /releaseAudio\(owner\.current\);/);
});

test("the bot check says what it is for, in the same word the server requires (audit C1)", () => {
  const widget = src("signup/SignupAccount.jsx").match(/turnstile\.render\([^)]*\baction: "([^"]+)"/s)?.[1];
  const server = readFileSync(new URL("../supabase/functions/signup-check/logic.ts", import.meta.url), "utf8").match(/CAPTCHA_ACTION = "([^"]+)"/)?.[1];
  assert.match(widget ?? "", /^[a-z0-9_-]{1,32}$/i, "Cloudflare allows 32 letters, digits, _ and -");
  assert.equal(widget, server);
});

test("a check the server can't or won't confirm never blocks sign-up: the screen goes on to the email code", () => {
  const s = src("signup/SignupAccount.jsx");
  assert.match(s, /answer\?\.ok && answer\.exists/, "only a plain yes stops the email step");
});
