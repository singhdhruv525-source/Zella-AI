// CodeAnt on #747: the Glass override of Today's industry title, and CountUp ending on the exact figure.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const css = readFileSync(new URL("../src/styles/crm-look.css", import.meta.url), "utf8");
const motion = readFileSync(new URL("../src/CrmMotion.jsx", import.meta.url), "utf8");

test("Glass's title text override is as specific as the industry ink rule (both list p.td-head-biz), so it wins", () => {
  assert.match(css, /html:root:has\(\.ba-root\) \.td-head--industry \.td-head-title :is\(h1, p, p\.td-head-biz\) \{ position: relative; color: var\(--ind-ink\); \}/);
  assert.match(css, /html\[data-zella-theme="glass"\]:has\(\.ba-root\) \.td-head--industry \.td-head-title :is\(h1, p, p\.td-head-biz\) \{ color: inherit; \}/);
});

test("CountUp rounds only while it moves and ends on the exact figure (4.5 stays 4.5)", () => {
  assert.match(motion, /setShown\(t < 1 \? Math\.round\(begin \+ \(target - begin\) \* eased\) : target\);/);
});
