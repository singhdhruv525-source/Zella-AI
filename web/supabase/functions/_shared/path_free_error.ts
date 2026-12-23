// An error text without the address of any stored file (PRV-7, BE-5; CodeAnt on #258). A file's name is personal data
// ("ana-lopez-passport.jpg"), and an export's error goes where staff can read it: the audit log and the exports list.
// Used by the worker that writes the error (business-export) and by the list that shows it (owner-provision-business),
// so an error kept from before the worker removed addresses is shown without one too. Pure, so it is tested alone.
//
// Removed: everything after "file read failed" or "file upload failed", a quoted text that holds a path, and any word
// that is a web address or a path (with /, \ or %2F). A file's name may hold brackets, so a word ends at a space, and
// only the punctuation closing the sentence around it is kept.
const GONE = "[address removed]";
export function pathFreeError(raw: string): string {
  return raw
    .replace(/(file read failed(?: \(\d{3}\))?|file upload failed):[\s\S]*$/, "$1")
    .replace(/(["'])[^"']*(?:[\\/]|%2f|%5c)[^"']*(["']|$)/gi, `$1${GONE}$2`)
    .replace(/[^\s"'(]*(?:[\\/]|%2f|%5c)\S*?(?=[)\]}"',;.]*:?(?:\s|$))/gi, GONE);
}
