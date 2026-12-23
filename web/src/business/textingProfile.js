// A business's own Telnyx messaging profile in words (owner, 14 Dec 2026: each business has its own, made from the
// dashboard, so a STOP to one business never blocks another). Pure: tested in tests/textingProfile.test.mjs.
// a claim older than this can be taken again (zella_messaging_profile_claim, PROFILE_BUSY for 5 minutes)
const CLAIM_MS = 5 * 60 * 1000;
// Every action here needs the Telnyx key on the server and number orders switched on (owner-provision-business refuses
// otherwise). The read says which, as booleans; while either is off no action is offered and the reason is said
// (CodeAnt on #823). A read that doesn't say (an older server) offers the action, and the server still checks (UX-3).
function blockedBy(p) {
  if (p.telnyx_connected === false) return "Telnyx isn't connected on the server yet, so nothing can be made or changed here.";
  if (p.orders_on === false) return "Number orders are switched off. A Zella Voice owner switches them on in Platform settings; until then nothing is sent to Telnyx.";
  return null;
}
// The claim refuses a canceled business (BUSINESS_CLOSED) and a suspended one (BUSINESS_NOT_AVAILABLE), so making the
// profile is never offered there (CodeAnt on #823). Putting numbers on a ready profile isn't refused by it, so it stays.
function closedFor(b) {
  if (b?.cancelled_at) return "This business is canceled, so its messaging profile can't be made.";
  if (b?.suspended_at) return "This business is suspended, so its messaging profile can't be made until it is back.";
  return null;
}
export function textingProfileView(p, opts = {}) {
  const v = view(p, opts);
  const why = v.action && p ? blockedBy(p) ?? (v.action !== "Put numbers on the profile" ? closedFor(opts.business) : null) : null;
  return why ? { ...v, action: null, blocked: why } : v;
}
function view(p, { manage = false, now = 0 } = {}) {
  if (!p || typeof p.status !== "string") {
    return { tone: "neutral", word: "Couldn't check", detail: "The texting profile couldn't be read. Nothing was changed.", action: null, retry: true };
  }
  switch (p.status) {
    case "ready": {
      const on = Number(p.numbers_on_profile ?? 0), active = Number(p.numbers_active ?? 0);
      const numbers = active === 0 ? "No active number yet. Its number goes on the profile once it's assigned."
        : `${on} of ${active} active ${active === 1 ? "number" : "numbers"} on the profile.`;
      return { tone: "success", word: "Ready", numbers, action: manage && on < active ? "Put numbers on the profile" : null,
        detail: "Its own messaging profile at Telnyx: texts to the United States only, STOP and START replies name this business, and a daily spend limit." };
    }
    case "creating": {
      const since = Date.parse(p.updated_at ?? "");
      if (now && Number.isFinite(since) && now - since > CLAIM_MS) {
        return { tone: "danger", word: "Stopped", action: manage ? "Try again" : null,
          detail: "It was being made but didn't finish. Trying again finds a profile Telnyx already made and finishes it; it never makes a second one." };
      }
      return { tone: "neutral", word: "Being made", action: null, refresh: true, detail: "Telnyx is making it. Check again in a minute." };
    }
    case "failed":
      return { tone: "danger", word: "Not made", action: manage ? "Try again" : null,
        detail: `${p.error || "Telnyx didn't finish it."} Trying again finds a profile Telnyx already made and finishes it; it never makes a second one.` };
    default:
      return { tone: "neutral", word: "Not made yet", action: manage ? "Create messaging profile" : null,
        detail: "Texts from this business need its own messaging profile. Nothing is texted until texting is switched on." };
  }
}

// What a make or attach did, in words (TextingProfileCard): numbers Telnyx didn't take are counted, and a number that
// left this business while it was put on the profile (moved, paused or released) is named, since at Telnyx it now sits
// on this business's profile (CodeAnt on #823)
export function doneText(r, attach) {
  if (r?.numbers_error) return r.numbers_error;
  // a make Telnyx never answered: its claim is held, so the words say when to try again (CodeAnt on #823)
  if (r?.status === "creating" && r.error) return r.error;
  const missing = [...(r?.numbers_not_found ?? []), ...(r?.numbers_refused ?? []), ...(r?.numbers_unchecked ?? [])].length;
  const left = (r?.numbers_left_business ?? []).length;
  const head = attach ? "Done" : "Made";
  const parts = [];
  if (missing) parts.push(`${missing === 1 ? "1 number wasn't" : `${missing} numbers weren't`} put on it at Telnyx. Try again, or check the number at Telnyx.`);
  if (left) parts.push(`${left === 1 ? "1 number left this business" : `${left} numbers left this business`} while it was being put on, so it isn't counted here. Put numbers on the profile from the business that has it now.`);
  if (parts.length) return `${head}, but ${parts.join(" Also, ")}`;
  if (attach) return "Done. Its numbers are on the profile.";
  return r?.status === "ready" ? "Made. Its messaging profile is ready." : "Not made. The reason is shown above.";
}

// One action on the card, then the profile read again: busy from the start until the read is back, so the old status
// and its button are never offered a second time meanwhile (CodeAnt on #823). Hands back { result } or { error }.
export async function actThenRead(act, read, setBusy) {
  setBusy(true);
  let out;
  try { out = { result: await act() }; } catch (error) { out = { error }; }
  try { await read(); } catch { /* the read says itself that it couldn't check */ } finally { setBusy(false); }
  return out;
}

// Why an action on the profile failed, in words that claim no more than is known (UX-10, NN-11): a refusal the server
// gave before sending anything (4xx) changed nothing; any other failure may have reached Telnyx.
export function failedText(e) {
  const status = Number(e?.status);
  if (status >= 400 && status < 500) return `Not done: ${e.message} Nothing was changed.`;
  return "The answer didn't come back, so it isn't known whether Telnyx did it. The status above is read again.";
}
