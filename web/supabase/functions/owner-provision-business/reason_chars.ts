// A reason's length in characters (Unicode code points), as PostgreSQL's length() and the page's reason box count it,
// never in UTF-16 units as .length does: an emoji is one character, not two (reviewer P3 on #602).
export const charCount = (s: string): number => [...s].length;
// the trimmed text, cut to at most `max` characters (whole code points, never half an emoji)
export function textChars(value: unknown, max: number): string {
  const s = typeof value === "string" ? value.trim() : "";
  const c = [...s];
  return c.length > max ? c.slice(0, max).join("") : s;
}
