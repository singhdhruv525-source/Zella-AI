// An error text without the address of any stored file (PRV-7, BE-5; CodeAnt on #258). A file's name is personal data
// ("ana-lopez-passport.jpg"), and an export's error goes where staff can read it: the audit log and the exports list.
// Used by the worker that writes the error (business-export) and by the list that shows it (owner-provision-business),
// so an error kept from before the worker removed addresses is shown without one too. Pure, so it is tested alone.
//
// Removed: everything after "file read failed" or "file upload failed"; a quoted text that holds a path; a request's own
// address in brackets, "url (https://...)", where a space is always encoded; from any other unquoted path
// or web address (with /, \\ or %2F) to the end of its line, because a file's name may hold spaces and nothing says where it ends
// (CodeAnt on #258, 23 Dec 2026); and a file's name on its own, with the words before it back to the last : ; or quote, for the
// same reason. Our own part files (calls.csv, manifest.json) are not a person's and stay readable.
const GONE = "[address removed]";
const PERSONS_FILE = "(?:jpe?g|png|gif|webp|heic|heif|bmp|tiff?|svg|pdf|docx?|xlsx?|pptx?|rtf|txt|mp3|m4a|wav|ogg|mp4|mov|webm|zip)";
export function pathFreeError(raw: string): string {
  return raw
    .replace(/(file read failed(?: \(\d{3}\))?|file upload failed):[\s\S]*$/, "$1")
    .replace(/(["'])[^"'\n]*(?:[\\/]|%2f|%5c)[^"'\n]*(["']|$)/gim, `$1${GONE}$2`)
    .replace(/\(https?:\/\/\S*\)(?=[:;,.]?(?:\s|$))/gi, `(${GONE})`)
    .replace(/[^\s"'(]*(?:[\\/]|%2f|%5c)[^\n]*/gi, GONE)
    .replace(new RegExp(`[^\\n:;"']*\\.${PERSONS_FILE}\\b`, "gi"), (m) => `${/^\s/.test(m) ? " " : ""}${GONE}`);
}
