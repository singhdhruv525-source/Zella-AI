// Zella Voice - compares a presented secret (a server key, a signature) with the expected one in constant time: every
// byte is compared and the lengths are folded in, with no early exit, so how long the answer takes says nothing
// about how much of a guess was right. Use it for every secret comparison, never === or !==.
const enc = new TextEncoder();

export function sameText(a: string, b: string): boolean {
  const x = enc.encode(a), y = enc.encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}
