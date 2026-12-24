// The self sign-up's calls to the server (ARCHITECTURE §10.21): the applicant functions of sql/zella_self_signup.sql
// (signed in only; each checks the caller and works only on their own application) and the signup-check function
// (is sign-up open, does an email have an account, and the voices, consent text, industries and price list).
import { supabase } from "../supabase";
import { reportRequest } from "./helpChat";

const rpc = async (fn, args = {}) => {
  const { data, error, status } = await supabase.rpc(fn, args);
  reportRequest(fn, !error);   // the same request failing 3 times in a row calls the team in Zella Voice Help (D-341)
  if (error) throw Object.assign(new Error(error.message || "request failed"), { status });   // tells a refusal from a failure
  return data;
};

// the signup-check function: { ok, ... } or { ok: false, state: "not_available" }; a refusal or a failed call throws
async function check(body) {
  const { data, error } = await supabase.functions.invoke("signup-check", { body });
  if (error) {
    let detail = null;
    try { detail = await error.context?.json?.(); } catch { detail = null; }
    const e = new Error(detail?.error === "rate_limited" ? "RATE_LIMITED" : detail?.error || "request failed");
    e.code = detail?.error ?? null;
    e.status = error.context?.status ?? 0;
    throw e;
  }
  return data;
}

export const signupAvailable = async () => (await check({ action: "available" }))?.available === true;
export const emailExists = (email, captchaToken) => check({ action: "email_exists", email, captcha_token: captchaToken ?? "" });
export const loadCatalog = () => check({ action: "catalog" });

export const signupStatus = () => rpc("zella_signup_status");
export const signupStart = () => rpc("zella_signup_start");
export const saveConsent = (kind, version, hash, accept = true) => rpc("zella_signup_consent", { p_kind: kind, p_version: version, p_hash: hash, p_accept: accept });
export const saveBusiness = (fields, key) => rpc("zella_signup_business_save", { p: fields, p_key: key });
export const saveTeach = (section, content, confirmed) => rpc("zella_signup_teach_save", { p_section: section, p_content: content, p_confirmed: confirmed });
export const saveVoice = (voiceId, languages, name, greeting) => rpc("zella_signup_voice_save", { p_voice_id: voiceId, p_languages: languages, p_name: name, p_greeting: greeting });
export const choosePlan = (tier, interval, addons) => rpc("zella_signup_plan_choose", { p_tier: tier, p_interval: interval, p_addons: addons });
export const confirmReview = (hashes) => rpc("zella_signup_review_confirm", { p_hashes: hashes });
// D-348: the steps the Zella Voice team filled in, and confirming them (one, or "all")
export const draftMarks = () => rpc("zella_signup_draft_marks");
export const confirmDraftMark = (key) => rpc("zella_signup_draft_confirm", { p_key: key });

// Terms and Privacy: the current published text (anyone may read it), { id, version, body, draft }
export const legalCurrent = (kind) => rpc("zella_legal_current", { p_kind: kind });

// Self sign-up is the ONLY place an email code may create an account (D-324); the business sign-in never does.
export async function sendSignupCode(email, captchaToken) {
  const options = { shouldCreateUser: true, emailRedirectTo: `${window.location.origin}/signup/account` };
  if (captchaToken) options.captchaToken = captchaToken;
  const { error } = await supabase.auth.signInWithOtp({ email, options });
  if (error) throw error;
}
export async function verifySignupCode(email, token) {
  const { error } = await supabase.auth.verifyOtp({ email, token, type: "email" });
  if (error) throw error;
}
export async function signUpWith(provider) {
  const { error } = await supabase.auth.signInWithOAuth({ provider, options: { redirectTo: `${window.location.origin}/signup/account` } });
  if (error) throw error;
}

// Payment (§10.21 step 8): billing-api names no business; the database finds the caller's own reviewed application.
// The page sends a key and the total it showed (the server's own preview, a check only: the server prices again and
// refuses PRICE_CHANGED with its new quote when they differ); at Pay, the sha256 of the approved words it showed.
async function billing(action, payload) {
  const { data, error } = await supabase.functions.invoke("billing-api", { body: { action, ...payload } });
  reportRequest(`billing-api:${action}`, !error);
  if (error) {
    let body = null;
    try { body = await error.context?.json(); } catch { body = null; }
    throw Object.assign(new Error(typeof body?.code === "string" ? body.code : "request failed"),
      { code: typeof body?.code === "string" ? body.code : null, quote: body?.quote && typeof body.quote === "object" ? body.quote : null });
  }
  return data;
}
// the form opens when the page loads (no agreement yet); the agreement is recorded when the applicant presses Pay
export const signupPayStart = (key, shownTotal) => billing("signup_checkout_start", { idempotency_key: key, expected_total_minor: shownTotal });
export const signupPayAgree = (consentHash, shownTotal) => billing("signup_checkout_agree", { consent: true, consent_hash: consentHash, expected_total_minor: shownTotal });
// the price before anything is made: a read of the caller's own application once a plan is chosen (Review and Payment), no Stripe
export const signupPayPreview = () => rpc("zella_signup_checkout_preview");
export const signupPayReturn = () => billing("signup_checkout_return", {});

// The setup checklist after payment (§10.21 step 9; sql/zella_signup_checklist.sql): each function finds the caller's
// own paid application; none names a business. Each answer is { items, status }.
export const checklistStatus = () => rpc("zella_signup_checklist_status");
export const reserveNumber = (choice, details) => rpc("zella_signup_number_reserve", { p_choice: choice, p: details });
export const saveNotifications = (prefs) => rpc("zella_signup_notifications_save", { p: prefs });
// the owner calls the receptionist from their own phone: the request records the intent only and takes no number
export const requestTestCall = () => rpc("zella_signup_test_call_request");
export const submitSignup = () => rpc("zella_signup_submit");

// The ID photo: the owner-onboarding function's upload path (signup: true makes it check the applicant's own paid
// application instead of an owner's membership), a one time upload link into the private bucket, then the confirm.
async function onboarding(action, payload) {
  const { data, error } = await supabase.functions.invoke("owner-onboarding", { body: { action, signup: true, ...payload } });
  reportRequest(`owner-onboarding:${action}`, !error);
  if (error) {
    let body = null;
    try { body = await error.context?.json(); } catch { body = null; }
    throw Object.assign(new Error(typeof body?.code === "string" ? body.code : "request failed"), { code: typeof body?.code === "string" ? body.code : null });
  }
  return data;
}
export async function uploadIdPhoto(businessId, file) {
  const meta = { businessId, kind: "owner_identity", fileName: file.name || "id-photo", mimeType: file.type, size: file.size };
  const { path, token } = await onboarding("identity_upload_url", meta);
  const { error } = await supabase.storage.from("business-documents").uploadToSignedUrl(path, token, file, { contentType: file.type });
  if (error) throw new Error("upload failed");
  return onboarding("identity_upload_confirm", { ...meta, path });
}
