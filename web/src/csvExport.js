// The business's CSV export (Settings > Data): plain text cells, formulas defused, and every moment twice: as stored
// (UTC) and on the business's clock, with the zone named in the header (date and time zone review of 2 Dec 2026, F12;
// the platform audit export's "When (UTC)" is the model).
import { zoneName, zoneStamp } from "./lib/time.js";

const TIME_COLUMN = /(_at|_time)$/;

const cell = (v) => {
  let s = v === null || v === undefined ? "" : String(v);
  if (/^[=+\-@]/.test(s)) s = `'${s}`;   // stops spreadsheets running it as a formula
  return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;   // a bare CR can start a row in some readers
};

export function exportCsv(rows, columns, zone) {
  const local = zoneName(zone);
  const head = columns.flatMap((c) => (TIME_COLUMN.test(c) ? [`${c} (UTC)`, `${c} (${local})`] : [c]));
  const line = (r) => columns.flatMap((c) => (TIME_COLUMN.test(c) ? [cell(r[c]), cell(zoneStamp(r[c], zone))] : [cell(r[c])])).join(",");
  return [head.map(cell).join(","), ...rows.map(line)].join("\n");
}
