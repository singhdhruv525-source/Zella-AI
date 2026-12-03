// A badge's initials: the first letter or digit of the name's first two words, skipping marks such as "&"
// ("Beauty & Salon" is BS). Pure: web/tests/industryBadgeInitials.test.mjs.
export const initialsOf = (name) => String(name ?? "").trim().split(/\s+/)
  .filter((w) => /^[\p{L}\p{N}]/u.test(w)).slice(0, 2).map((w) => [...w][0]).join("").toUpperCase() || "?";
