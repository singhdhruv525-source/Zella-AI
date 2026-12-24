// Every dialog that becomes a bottom sheet on a phone (navigation/BottomSheet.jsx useSheetEnhancer targets
// .bp-panel and .owner-modal dialogs) carries its own drag strip (SheetGrip) as its first child, so the enhancer
// never has to add markup to elements React owns.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const SRC = fileURLToPath(new URL("../src", import.meta.url));
const files = (dir) => readdirSync(dir).flatMap((n) => {
  const p = join(dir, n);
  return statSync(p).isDirectory() ? files(p) : /\.jsx$/.test(n) ? [p] : [];
});

test("each sheet dialog in the app has a drag strip as its first child", () => {
  const found = [];
  for (const f of files(SRC)) {
    const lines = readFileSync(f, "utf8").split("\n");
    lines.forEach((line, i) => {
      const dialog = /role="dialog"/.test(line) && /className=\{?[`"][^`"]*\b(owner-modal|bp-panel)\b(?![-\w])/.test(line);
      if (!dialog) return;
      found.push(`${f.slice(SRC.length + 1)}:${i + 1}`);
      assert.match(lines[i + 1] ?? "", /^\s*<SheetGrip \/>\s*$/, `${f.slice(SRC.length + 1)}:${i + 1} has no SheetGrip as its first child`);
    });
  }
  // 18: the Verification desk's reject dialog (admin/VerificationDesk.jsx, 1 Dec 2026)
  // 19: the guarded change dialog (admin/GuardDialog.jsx, owner decisions R1, R2 and D2, 2 Dec 2026)
  // 2: since the pop-up system (owner decision MA3, 2 Dec 2026) every admin pop-up is a Popup (below); the two left
  // here were the business CRM's own booking and spam incident panels; the booking one is in the kit since 24 Dec 2026 (D-376)
  assert.equal(found.length, 1, `sheet dialogs found: ${found.join(", ")}`);
});

test("every Popup carries its own drag strip as its first child, so a phone sheet never needs markup added", () => {
  const popup = readFileSync(join(SRC, "ui/Popup.jsx"), "utf8");
  assert.match(popup, /onPointerDown=\{down\}[^\n]*\n\s*<span className="zp-grip" aria-hidden="true"><i \/><\/span>/);
  assert.match(readFileSync(join(SRC, "ui/popup.css"), "utf8"), /\.zp-grip \{ display: flex;[^}]*touch-action: none;/);
});
