// The preview lines a voice card can play (owner, 21 Dec 2026, like Cartesia's Voice Library): a short line for each
// kind of call, with the business's name filled in, and "Write your own" (120 characters, 5 custom previews a day,
// counted by the voice-sample function). Pure, so it is tested without a browser (tests/selfSignup.test.mjs).
import { RECEPTIONIST } from "../receptionistName.js";
export const CUSTOM_MAX = 120;
export const CUSTOM_PER_DAY = 5;

// The keys and English words match the voice-sample function's own lines (logic.ts PRESET_LINES), so the line quoted on
// the card is the line the voice says (CodeAnt #919)
export const PREVIEW_LINES = [
  { key: "answer", label: "Answering calls", text: `Thanks for calling {business}, this is ${RECEPTIONIST}. How can I help you today?` },
  { key: "customer_service", label: "Customer service", text: "I'm sorry about that. Let me look into it and get this fixed for you right away." },
  { key: "booking", label: "Booking", text: "I have an opening on Thursday at 2:30 PM, or Friday morning at 10. Which works better for you?" },
  { key: "sales", label: "Sales", text: "Thanks for your interest in {business}. Can I ask a couple of quick questions so we can give you an exact quote?" },
  { key: "emergency", label: "Emergency", text: "That sounds urgent. I'm putting you through to our on call team right now. Please stay on the line." },
  { key: "after_hours", label: "After hours", text: "We're closed right now, but I can book you for first thing tomorrow or take a message for the team." },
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
  if (key !== "custom") return { line: PREVIEW_LINES.some((l) => l.key === key) ? key : "answer" };
  const text = cleanCustom(custom);
  return text ? { line: "custom", text } : null;
}
