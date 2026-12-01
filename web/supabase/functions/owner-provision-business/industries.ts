// The Industries page's edge actions (sql/zella_admin_industries.sql; owner decisions E3 and E5).
//
// Every action runs as the admin themselves (the caller's own client), like documents_page: the database checks the
// permission and the two step sign in again, decides, and writes its audit row in its own transaction, so this
// module only checks the shape of the request and puts the database's codes into words (ARC-3, NN-6). The older
// actions industries_list, industry_save and industry_create stay for web apps that still use them (DB-6).

import type { SupabaseClient } from "@supabase/supabase-js";

type Json = Record<string, unknown>;

export type IndustryKit = {
  text: (v: unknown, max?: number) => string;
  requireId: (v: unknown, label?: string) => string;
  InputError: new (message: string, status?: number) => Error;
};

// What index.ts checks before an action runs; the database checks it again (and the owner role where noted).
export const INDUSTRY_PERMISSIONS: Record<string, string> = {
  industry_page: "businesses.view",
  industry_draft_diff: "businesses.view",
  industry_safety_lines: "businesses.view",
  industry_draft_save: "platform.configure",
  industry_publish: "platform.configure",               // a draft that changes safety lines: zella_owner only (database)
  industry_safety_lines_save: "platform.configure",     // zella_owner only (database, E5)
  industry_status_set: "platform.configure",            // zella_owner only (database)
  business_industry: "businesses.view",                 // one business's version, updates and effective configuration
  industry_update_accept: "businesses.manage",          // on the business's behalf, with a reason (I1)
  industry_update_undo: "businesses.manage",            // within 30 days, with a reason (I1)
  industry_safety_apply_all: "platform.configure",      // zella_owner only (database, I2)
};

export const INDUSTRY_LAUNCH_STATES = ["not_launched", "pilot", "launched"] as const;
export const INDUSTRY_PAGE_SIZES = [25, 50, 100] as const;
export const INDUSTRY_SECTIONS = ["details", "terminology", "automation_defaults", "modules"] as const;
export const SAFETY_LINES_MAX = 4000;
export const REASON_MAX = 500;

// The database's refusals: [words, HTTP status]. The code goes back too (response field `code`).
export const INDUSTRY_ERRORS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role can't do this. Ask a Zella Voice owner to change your role or its permissions.", 403],
  MFA_REQUIRED: ["Enter the code from your authenticator app to continue.", 403],
  OWNER_ONLY: ["Only a Zella Voice owner can do this. Nothing was changed.", 403],
  INVALID_INPUT: ["Something in the request wasn't valid. Reload the page and try again. Nothing was changed.", 400],
  NOT_FOUND: ["That industry no longer exists. Reload the list. Nothing was changed.", 404],
  STALE: ["Someone else changed this while you had it open. Reload to see their change. Nothing was changed.", 409],
  NO_CHANGE: ["That is already the saved value. Nothing was changed.", 409],
  NO_DRAFT: ["There is no draft to publish. Reload the page. Nothing was changed.", 409],
  MODULE_REMOVED: ["A module businesses may use can't be removed. Switch it off instead. Nothing was changed.", 400],
  REASON_REQUIRED: ["Say why, in 10 to 500 characters. It goes in the audit log. Nothing was changed.", 400],
  LEGAL_REVIEW_REQUIRED: ["This industry is regulated. Confirm that counsel reviewed the safety lines. Nothing was changed.", 400],
  EVAL_REQUIRED: ["This draft needs a recorded evaluation result before it can be published. Nothing was published.", 409],
  UNDO_EXPIRED: ["The 30 days to undo this update have passed. Nothing was changed.", 409],
  SAFETY_LINES_ONLY: ["Only safety lines can be applied to every business at once. Nothing was changed.", 400],
  CONFIRMATION_REQUIRED: ["Type APPLY TO ALL to confirm. Nothing was changed.", 400],
  EVAL_FAILED: ["This draft's evaluation failed, so it can't be published. Fix the draft and evaluate it again. Nothing was published.", 409],
};
const NOT_INSTALLED = "Industry versions need the latest Zella Voice database update. Nothing was changed.";

const isPlainObject = (v: unknown): v is Json => Boolean(v) && typeof v === "object" && !Array.isArray(v);

// A module slug from its name, as the old industry_save made them, unique within the list.
export function moduleSlug(name: string, used: Set<string>) {
  const base = name.toLowerCase().replace(/&/g, " and ").replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 60) || "item";
  let slug = base;
  let n = 2;
  while (used.has(slug)) slug = `${base}-${n++}`.slice(0, 60);
  used.add(slug);
  return slug;
}

export function industryHandlers(fields: Json, kit: IndustryKit, caller?: SupabaseClient) {
  const { text, requireId, InputError } = kit;

  const need = () => {
    if (!caller) throw new InputError("Not available", 500);
    return caller;
  };
  const refused = (error: { message?: string; code?: string }) => {
    if (error.code === "PGRST202") return Object.assign(new InputError(NOT_INSTALLED, 503), { code: "NOT_INSTALLED" });
    const code = Object.keys(INDUSTRY_ERRORS).find((c) => new RegExp(`\\b${c}\\b`).test(error.message ?? ""));
    if (!code) return error;
    return Object.assign(new InputError(INDUSTRY_ERRORS[code][0], INDUSTRY_ERRORS[code][1]), { code });
  };
  const call = async (fn: string, args: Json) => {
    const { data, error } = await need().rpc(fn, args);
    if (error) throw refused(error);
    return data;
  };
  const revision = (v: unknown, min: number) => {
    const n = Number(v);
    if (!Number.isInteger(n) || n < min || n > 1_000_000) throw new InputError("Reload the page and try again");
    return n;
  };
  const reason = (v: unknown) => {
    if (typeof v !== "string") throw new InputError("Say why, in 10 to 500 characters");
    const r = v.trim();
    if (r.length > REASON_MAX) throw new InputError(`Keep the reason to ${REASON_MAX} characters`);
    return r;
  };

  // One page of industries with exact totals. A database without the function answers { available: false }.
  const industryPage = async () => {
    const state = fields.launchState === undefined || fields.launchState === "" ? "all" : text(fields.launchState, 20);
    if (state !== "all" && !(INDUSTRY_LAUNCH_STATES as readonly string[]).includes(state)) throw new InputError("Unknown launch state filter");
    const p: Json = { launchState: state };
    if (fields.search !== undefined && fields.search !== null) {
      if (typeof fields.search !== "string") throw new InputError("Search must be text");
      const search = fields.search.trim();
      if (search.length > 80) throw new InputError("Keep the search to 80 characters");
      if (search) p.search = search;
    }
    const page = Math.floor(Number(fields.page));
    p.page = Number.isFinite(page) && page > 0 ? Math.min(page, 100_000) : 0;
    const size = Number(fields.size);
    p.size = (INDUSTRY_PAGE_SIZES as readonly number[]).includes(size) ? size : 25;
    const { data, error } = await need().rpc("zella_admin_industries_page", { p });
    if (error?.code === "PGRST202") return { available: false };
    if (error) throw refused(error);
    return { available: true, ...(isPlainObject(data) ? data : {}) };
  };

  const industryDraftDiff = async () => await call("zella_admin_industry_draft_diff", { p_industry_id: requireId(fields.industryId, "industry") });

  // Changes to a draft: any of details, terminology, automation_defaults, modules. The database checks every value;
  // here unknown sections are refused and a new module gets a slug from its name.
  const industryDraftSave = async () => {
    const industryId = requireId(fields.industryId, "industry");
    const expected = revision(fields.expectedRevision, 0);
    if (!isPlainObject(fields.changes)) throw new InputError("Nothing to save");
    const changes: Json = {};
    for (const [key, value] of Object.entries(fields.changes)) {
      if (key === "safety_rules") throw new InputError("Safety lines are saved on their own, by a Zella Voice owner");
      if (!(INDUSTRY_SECTIONS as readonly string[]).includes(key)) throw new InputError("Unknown part of the industry");
      changes[key] = value;
    }
    if (!Object.keys(changes).length) throw new InputError("Nothing to save");
    if ("modules" in changes) {
      if (!Array.isArray(changes.modules) || changes.modules.length > 60) throw new InputError("Modules must be a list of at most 60");
      const used = new Set<string>(changes.modules.map((m) => isPlainObject(m) && typeof m.slug === "string" ? m.slug : "").filter(Boolean));
      changes.modules = changes.modules.map((m) => {
        if (!isPlainObject(m)) throw new InputError("Every module needs a name");
        const name = typeof m.name === "string" ? m.name.trim() : "";
        if (!name) throw new InputError("Every module needs a name");
        const out: Json = { slug: typeof m.slug === "string" && m.slug ? m.slug : moduleSlug(name, used), name };
        if ("description" in m) out.description = m.description;
        if ("is_active" in m) out.is_active = m.is_active;
        return out;
      });
    }
    return call("zella_admin_industry_draft_save", { p_industry_id: industryId, p_changes: changes, p_expected_revision: expected });
  };

  // The safety lines in force (current version), the live ones and the draft's, to show before anyone edits them.
  const industrySafetyLines = async () => await call("zella_admin_industry_safety_lines", { p_industry_id: requireId(fields.industryId, "industry") });

  // expectedRevision: the draft's revision (0: no draft); expectedVersion: the current_version the editor loaded.
  const industrySafetyLinesSave = async () => {
    const industryId = requireId(fields.industryId, "industry");
    const expected = revision(fields.expectedRevision, 0);
    const version = revision(fields.expectedVersion, 1);
    if (fields.safetyLines !== null && typeof fields.safetyLines !== "string") throw new InputError("Safety lines must be text");
    const lines = typeof fields.safetyLines === "string" ? fields.safetyLines.trim() : "";
    if (lines.length > SAFETY_LINES_MAX) throw new InputError(`Keep the safety lines to ${SAFETY_LINES_MAX} characters`);
    return call("zella_admin_industry_safety_lines_save", {
      p_industry_id: industryId, p_safety_lines: lines || null, p_expected_revision: expected, p_expected_version: version,
      p_reason: reason(fields.reason), p_legal_review_confirmed: fields.legalReviewConfirmed === true,
    });
  };

  const industryPublish = async () => {
    const industryId = requireId(fields.industryId, "industry");
    const expected = revision(fields.expectedRevision, 1);
    if (fields.note !== undefined && fields.note !== null && typeof fields.note !== "string") throw new InputError("The note must be text");
    const note = typeof fields.note === "string" ? fields.note.trim() : "";
    if (note.length > REASON_MAX) throw new InputError(`Keep the note to ${REASON_MAX} characters`);
    return call("zella_admin_industry_publish", { p_industry_id: industryId, p_expected_revision: expected, p_note: note || null });
  };

  const industryStatusSet = async () => {
    const industryId = requireId(fields.industryId, "industry");
    const states = INDUSTRY_LAUNCH_STATES as readonly string[];
    const launch = text(fields.launchState, 20), expectedLaunch = text(fields.expectedLaunchState, 20);
    if (!states.includes(launch) || !states.includes(expectedLaunch)) throw new InputError("Choose not launched, pilot or launched");
    if (typeof fields.regulated !== "boolean" || typeof fields.expectedRegulated !== "boolean") throw new InputError("Say whether the industry is regulated");
    return call("zella_admin_industry_status_set", {
      p_industry_id: industryId, p_launch_state: launch, p_regulated: fields.regulated,
      p_expected_launch_state: expectedLaunch, p_expected_regulated: fields.expectedRegulated, p_reason: reason(fields.reason),
    });
  };

  // I1: one business's industry version and updates; accept or undo on its behalf (the owner does it in the business
  // app through zella_business_industry_update_accept and _undo)
  const businessIndustry = async () => await call("zella_business_industry", { p_business_id: requireId(fields.businessId) });
  const updateDecision = (fn: string) => async () => await call(fn, {
    p_update_id: requireId(fields.updateId, "update"), p_expected_version: revision(fields.expectedVersion, 1), p_reason: reason(fields.reason),
  });
  // I2: a published version's safety lines to every business of the industry at once. Safety lines only.
  const industrySafetyApplyAll = async () => {
    const industryId = requireId(fields.industryId, "industry");
    if (fields.section !== undefined && fields.section !== "safety_rules") throw new InputError("Only safety lines can be applied to every business at once");
    if (typeof fields.confirm !== "string") throw new InputError("Type APPLY TO ALL to confirm");
    return await call("zella_admin_industry_safety_apply_all", {
      p_industry_id: industryId, p_section: "safety_rules", p_version: revision(fields.version, 1), p_reason: reason(fields.reason), p_confirm: fields.confirm,
    });
  };

  const handlers: Record<string, () => Promise<unknown>> = {
    business_industry: businessIndustry,
    industry_update_accept: updateDecision("zella_admin_industry_update_accept"),
    industry_update_undo: updateDecision("zella_admin_industry_update_undo"),
    industry_safety_apply_all: industrySafetyApplyAll,
    industry_page: industryPage,
    industry_draft_diff: industryDraftDiff,
    industry_draft_save: industryDraftSave,
    industry_safety_lines: industrySafetyLines,
    industry_safety_lines_save: industrySafetyLinesSave,
    industry_publish: industryPublish,
    industry_status_set: industryStatusSet,
  };
  return { handlers };
}
