// Sending a request to Zella Voice from the CRM's Settings (support, problem, feature, feedback, plan change,
// cancellation), and what to say when it fails: always words, never the database's own message.
// Every request carries a reference of its own (metadata.details.ref). When no answer comes back, the request is looked
// up by it, so "Try again" is offered only when it is known not to have arrived, and nobody sends the same one twice.
const LOST = /failed to fetch|network|load failed/i;
const KEPT = "What you typed is still here.";

// say: the page's words for a known refusal (it returns an unknown error's message as it is)
export function requestProblem(error, say, kept = KEPT) {
  const raw = String(error?.message ?? error ?? "");
  const words = say(error);
  return { unsure: false, message: words && words !== raw ? words : `Your request wasn't sent. ${kept} Try again.` };
}
const problem = ({ message, unsure }, ref) => Object.assign(new Error(message), { unsure }, unsure ? { ref } : {});

// Looks for a request by its reference, twice, 2 seconds apart (it may still be on its way, or the connection may just be
// coming back). Answers { arrived: true }, or throws the
// words: it didn't arrive (unsure false), or the list can't be read (unsure true, with the reference to check again).
export async function checkRequest({ find, kept = KEPT, pause = (ms) => new Promise((r) => setTimeout(r, ms)) }, ref) {
  for (const last of [false, true]) {
    let answer;
    try { answer = await find(ref); } catch (thrown) { answer = { error: thrown }; }
    if (answer.data?.length) return { arrived: true };
    if (!last) { await pause(2000); continue; }
    if (answer.error) throw problem({ unsure: true, message: `The connection dropped and Your requests can't be read, so we can't tell if your request was sent. ${kept} Check again before you send it.` }, ref);
  }
  throw problem({ unsure: false, message: `The connection dropped and your request didn't arrive. ${kept} Try again.` });
}

// call(name, args): the client's rpc; find(ref): the request with that reference; both answer { data, error }.
// Answers { arrived } (true when the answer was lost but the request is there), or throws the words to show.
export async function sendRequest(io, args) {
  const ref = crypto.randomUUID();
  let answer;
  try { answer = await io.call("zella_business_request", { ...args, p_details: { ...args.p_details, ref } }); }
  catch (thrown) { answer = { error: thrown }; }
  if (!answer.error) return { arrived: false };
  // no answer from the database: the network failed, or a gateway in front of it gave up
  const lost = LOST.test(String(answer.error.message ?? answer.error)) || (answer.status >= 500 && !answer.error.code);
  if (lost) return checkRequest(io, ref);
  throw problem(requestProblem(answer.error, io.say, io.kept));
}
