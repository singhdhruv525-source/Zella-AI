// A business's own Telnyx messaging profile in words (owner, 14 Dec 2026: each business has its own, made from the
// dashboard, so a STOP to one business never blocks another). Pure: tested in tests/textingProfile.test.mjs.
export function textingProfileView(p, { manage = false } = {}) {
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
    case "creating":
      return { tone: "neutral", word: "Being made", action: null, detail: "Telnyx is making it. Check again in a minute." };
    case "failed":
      return { tone: "danger", word: "Not made", action: manage ? "Try again" : null,
        detail: `${p.error || "Telnyx didn't finish it."} Trying again finds a profile Telnyx already made and finishes it; it never makes a second one.` };
    default:
      return { tone: "neutral", word: "Not made yet", action: manage ? "Create messaging profile" : null,
        detail: "Texts from this business need its own messaging profile. Nothing is texted until texting is switched on." };
  }
}

// Why an action on the profile failed, in words that claim no more than is known (UX-10, NN-11): a refusal the server
// gave before sending anything (4xx) changed nothing; any other failure may have reached Telnyx.
export function failedText(e) {
  const status = Number(e?.status);
  if (status >= 400 && status < 500) return `Not done: ${e.message} Nothing was changed.`;
  return "The answer didn't come back, so it isn't known whether Telnyx did it. The status above is read again.";
}
