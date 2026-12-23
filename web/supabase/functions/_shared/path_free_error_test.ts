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
  ["a path on its own", "object 9f/customers/ana-lopez.jpg is locked", "object [address removed] is locked"],
  ["an encoded path", "object 9f%2Fcustomers%2Fana-lopez.jpg is locked", "object [address removed] is locked"],
  ["a Windows style path", "object 9f\\customers\\ana-lopez.jpg is locked", "object [address removed] is locked"],
  ["a server's JSON answer", 'files: {"message":"Failing row","details":"9f/customers/ana-lopez.jpg"}', 'files: {"message":"Failing row","details":"[address removed]"}'],
  ["a server's JSON answer, a name with spaces", 'files: {"details":"9f/customers/ana lopez.jpg","code":"1"}', 'files: {"details":"[address removed]","code":"1"}'],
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
  for (const m of ["calls: upload failed", "the claim was lost", "manifest upload failed", "customers: the read answered nothing", "stopped three times", ""]) assertEquals(pathFreeError(m), m);
});
