// The preview lines a voice card can play (owner, 21 Dec 2026, like Cartesia's Voice Library): a short line for each
// kind of call, with the business's name filled in, and "Write your own" (120 characters, 5 custom previews a day,
// counted by the voice-sample function). Pure, so it is tested without a browser (tests/selfSignup.test.mjs).
export const CUSTOM_MAX = 120;
export const CUSTOM_PER_DAY = 5;

export const PREVIEW_LINES = [
  { key: "answering", label: "Answering calls", text: "Thanks for calling {business}, this is Ava. How can I help you today?" },
  { key: "customer_service", label: "Customer service", text: "I'm sorry about that. Let me look into it and make this right for you." },
  { key: "booking", label: "Booking", text: "I have Tuesday at 10 AM or Wednesday at 2 PM open. Which works better for you?" },
  { key: "sales", label: "Sales", text: "Great question. Our most popular option has everything you need to get started." },
  { key: "emergency", label: "Emergency", text: "That sounds urgent. I'm putting you through to the person on call right now." },
  { key: "after_hours", label: "After hours", text: "{business} is closed right now, but I can take a message or book you in for tomorrow." },
];

const fill = (text, business) => text.replaceAll("{business}", String(business || "").trim() || "your business");
export const lineText = (key, business) => fill((PREVIEW_LINES.find((l) => l.key === key) ?? PREVIEW_LINES[0]).text, business);
export const lineLabel = (key) => (key === "custom" ? "Write your own" : (PREVIEW_LINES.find((l) => l.key === key) ?? PREVIEW_LINES[0]).label);

// a custom line as the function takes it: trimmed, single spaced, at most 120 characters, or null when empty
export function cleanCustom(text) {
  const t = String(text ?? "").replace(/\s+/g, " ").trim();
  return t ? t.slice(0, CUSTOM_MAX) : null;
}

// what one press asks the voice-sample function for: { line } for a preset line, { line: "custom", text } for your own
export function sampleRequest(key, custom) {
  if (key !== "custom") return { line: PREVIEW_LINES.some((l) => l.key === key) ? key : "answering" };
  const text = cleanCustom(custom);
  return text ? { line: "custom", text } : null;
}
