// The compact chat history jumps to the newest message only when the reader is already near the bottom, so reading
// older messages is never interrupted by a new one (CodeAnt on PR 935, 5006595729).
export const NEAR_BOTTOM_PX = 48;
export function nearBottom(el, slack = NEAR_BOTTOM_PX) {
  if (!el) return true;
  return el.scrollHeight - el.scrollTop - el.clientHeight <= slack;
}
