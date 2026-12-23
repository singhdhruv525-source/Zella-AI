// Create Business step 1 (D-298): the screen offers exactly what the database accepts. The list lives in the database
// (sql/zella_us_places.sql, zella_launch_place_problem, ARC-2); this keeps the screen's list (src/wizard/usPlaces.js) the
// same as it, so a choice on the screen is never refused and nothing the database refuses is offered (ARC-7).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { usTimeZones, usStates, usCountries } from "../src/wizard/usPlaces.js";

const sql = readFileSync(new URL("../../sql/zella_us_places.sql", import.meta.url), "utf8");
const fn = sql.slice(sql.indexOf("CREATE OR REPLACE FUNCTION public.zella_launch_place_problem"), sql.indexOf("revoke all on function public.zella_launch_place_problem"));
const listBefore = (code) => {
  const part = fn.slice(0, fn.indexOf(`'${code}'`));
  const block = part.slice(part.lastIndexOf("array["), part.lastIndexOf("]"));
  return [...block.matchAll(/'([^']+)'/g)].map((m) => m[1]);
};

test("the time zones offered are the ones the database accepts", () => {
  assert.deepEqual(usTimeZones("").map((z) => z.zone).sort(), listBefore("TIMEZONE_NOT_OFFERED").sort());
});

test("the states offered are the ones the database accepts", () => {
  assert.deepEqual(usStates("").map((s) => s.code).sort(), listBefore("STATE_NOT_OFFERED").sort());
});

test("the country offered is the one the database accepts", () => {
  assert.deepEqual(usCountries("").map(([code]) => code), ["US"]);
  assert.match(fn, /p_country <> 'US' then 'COUNTRY_NOT_OFFERED'/);
});
