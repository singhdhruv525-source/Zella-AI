import { assertEquals } from "jsr:@std/assert@1";
import { pathFreeError } from "./path_free_error.ts";

// CodeAnt, critical (#258): no error text that can name a stored file keeps the file's address, whatever put it there
const URL_ = "https://ref.supabase.co/storage/v1/object/business-documents/9f/customers/";
const cases: [string, string, string][] = [
  ["a failed read", "file read failed (500): 9f/customers/ana lopez passport.jpg", "file read failed (500)"],
  ["a failed read without a status", "file read failed: 9f/ana-lopez.jpg", "file read failed"],
  ["a failed copy", "file upload failed: 9f/ana-lopez.jpg", "file upload failed"],
  ["a failed read with words before it", "Error: file read failed (404): 9f/ana lopez.jpg", "Error: file read failed (404)"],
  ["a request with no answer", `error sending request for url (${URL_}ana-lopez.jpg): connection reset`, "error sending request for url ([address removed]): connection reset"],
  ["a file name with brackets", `error sending request for url (${URL_}scan(1)ana-lopez.jpg): connection reset`, "error sending request for url ([address removed]): connection reset"],
  ["an address at the end", `error sending request for url (${URL_}scan(1)ana-lopez.jpg)`, "error sending request for url ([address removed])"],
  ["another scheme", "could not open s3://business-documents/9f/ana-lopez.jpg", "could not open [address removed]"],
  ["an address in capitals", `failed: ${URL_.toUpperCase()}ANA-LOPEZ.JPG`, "failed: [address removed]"],
  ["an address without its scheme", "Invalid URL: 'storage/v1/object/business-documents/9f/ana-lopez.jpg'", "Invalid URL: '[address removed]'"],
  ["a path on its own", "object 9f/customers/ana-lopez.jpg is locked", "object [address removed]"],
  ["an encoded path", "object 9f%2Fcustomers%2Fana-lopez.jpg is locked", "object [address removed]"],
  ["a Windows style path", "object 9f\\customers\\ana-lopez.jpg is locked", "object [address removed]"],
  ["a server's JSON answer", 'files: {"message":"Failing row","details":"9f/customers/ana-lopez.jpg"}', 'files: {"message":"Failing row","details":"[address removed]"}'],
  ["a server's JSON answer, a name with spaces", 'files: {"details":"9f/customers/ana lopez.jpg","code":"1"}', 'files: {"details":"[address removed]","code":"1"}'],
  // a name with spaces, unquoted: nothing says where it ends (CodeAnt on #258, 23 Dec 2026)
  ["an unquoted name with spaces", "object 9f/customers/maria ana lopez passport.jpg is locked", "object [address removed]"],
  ["an unquoted name with spaces and no ending", "could not copy 9f/customers/maria ana lopez", "could not copy [address removed]"],
  ["an unquoted encoded path with spaces", "object 9f%2Fcustomers%2Fmaria ana lopez.jpg gone", "object [address removed]"],
  ["a web address with a bare space, no brackets", "GET https://ref.supabase.co/storage/v1/object/x/maria ana lopez.jpg 404", "GET [address removed]"],
  ["a web address with a bare space, in brackets", "url (https://ref.supabase.co/storage/v1/object/x/maria ana lopez.jpg): reset", "url ([address removed]"],
  ["a name on its own", "copy failed: maria ana lopez passport.jpg", "copy failed: [address removed]"],
  ["a name on its own, then words", "maria ana lopez.pdf could not be read", "[address removed] could not be read"],
  ["a second line is kept", "object 9f/ana lopez.jpg\nretry in 5 minutes", "object [address removed]\nretry in 5 minutes"],
  ["a server's answer cut in the middle", 'files: {"details":"9f/customers/ana lopez', 'files: {"details":"[address removed]'],
];
for (const [name, raw, want] of cases) {
  Deno.test(`pathFreeError: ${name}`, () => {
    const got = pathFreeError(raw);
    assertEquals(/lopez/i.test(got), false, got);
    assertEquals(got, want);
  });
}
Deno.test("pathFreeError: a message with no address is unchanged", () => {
  for (const m of ["calls: upload failed", "the claim was lost", "manifest upload failed", "customers: the read answered nothing", "stopped three times", "calls.csv: upload failed", "manifest.json upload failed", ""]) assertEquals(pathFreeError(m), m);
});
