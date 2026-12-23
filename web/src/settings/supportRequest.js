// Sending a request to Zella Voice from the CRM's Settings (support, problem, feature, feedback, plan change,
// cancellation), and what to say when it fails: always words, never the database's own message.
// Every request carries a reference of its own (metadata.details.ref). When no answer comes back, the request is looked
// up by it, so "Try again" is offered only when it wasn't found; and Try again sends the same reference, which the server
// answers with the first request if that one arrived after all (sql/zella_business_request_viewer.sql).
const LOST = /failed to fetch|network|load failed/i;
const KEPT = "What you typed is still here.";

// say: the page's words for a known refusal (it returns an unknown error's message as it is)
export function requestProblem(error, say, kept = KEPT) {
  const raw = String(error?.message ?? error ?? "");
  const words = say(error);
  return { unsure: false, message: words && words !== raw ? words : `Your request wasn't sent. ${kept} Try again.` };
}
// last: { ref, key }, the reference of what was sent and what it was, for Check again and Try again
const problem = ({ message, unsure }, last) => Object.assign(new Error(message), { unsure, last });

// Looks for a request by its reference, twice, 2 seconds apart (it may still be on its way, or the connection may just be
// coming back). Answers { arrived: true }, or throws the
// words: it didn't arrive (unsure false), or the list can't be read (unsure true); both with the reference (last).
export async function checkRequest({ find, kept = KEPT, pause = (ms) => new Promise((r) => setTimeout(r, ms)) }, last) {
  for (const second of [false, true]) {
    let answer;
    try { answer = await find(last.ref); } catch (thrown) { answer = { error: thrown }; }
    if (answer.data?.length) return { arrived: true };
    if (!second) { await pause(2000); continue; }
    if (answer.error) throw problem({ unsure: true, message: `The connection dropped and Your requests can't be read, so we can't tell if your request was sent. ${kept} Check again before you send it.` }, last);
  }
  throw problem({ unsure: false, message: `The connection dropped and your request didn't arrive. ${kept} Try again.` }, last);
}

// call(name, args): the client's rpc; find(ref): the request with that reference; both answer { data, error }.
// before: the failed one's { ref, key }: the same words are the same request, changed ones a new one.
// Answers { arrived } (true when the answer was lost but the request is there), or throws the words to show.
export async function sendRequest(io, args, before = null) {
  const key = JSON.stringify(args);
  const ref = before?.key === key ? before.ref : crypto.randomUUID();
  io.sending?.({ ref, key });
  let answer;
  try { answer = await io.call("zella_business_request", { ...args, p_details: { ...args.p_details, ref } }); }
  catch (thrown) { answer = { error: thrown }; }
  if (!answer.error) return { arrived: false };
  // no answer from the database: the network failed, or a gateway in front of it gave up
  const lost = LOST.test(String(answer.error.message ?? answer.error)) || (answer.status >= 500 && !answer.error.code);
  if (lost) return checkRequest(io, { ref, key });
  throw problem(requestProblem(answer.error, io.say, io.kept), { ref, key });
}

// The last request of one form whose outcome isn't known: { last, typed, message }, by the form's own name (person,
// business, form). Kept outside the page from the moment it is sent, so leaving the page and coming back shows it again,
// locked, with Check again, and another one can't be sent beside it (CodeAnt on #959). In memory only: it ends with the tab.
const held = new Map();
export const heldRequest = (name) => held.get(name) ?? null;

// Sends one form's request, or, while the last one isn't known (unsure, or held by an earlier visit), only looks for that
// one: it never sends beside it. typed: what the person wrote, as the form shows it. Answers and throws as the two above do.
export async function requestOnce(io, name, { args, typed, last = null, unsure = false }) {
  const open = unsure ? last : held.get(name)?.last ?? null;
  let mine = open;
  const isMine = () => mine && held.get(name)?.last.ref === mine.ref;
  const kept = io.kept ?? KEPT;
  try {
    const answer = open ? await checkRequest(io, open) : await sendRequest({ ...io, sending: (sent) => {
      mine = sent;
      held.set(name, { last: sent, typed, message: `Your last request may already have been sent. ${kept} Check again before you send it.` });
    } }, args, last);
    if (isMine()) held.delete(name);
    return answer;
  } catch (err) {
    if (isMine()) { if (err.unsure) held.set(name, { ...held.get(name), message: err.message }); else held.delete(name); }
    throw err;
  }
}
