// Sending a request to Zella Voice from the CRM's Settings (support, problem, feature, feedback, plan change,
// cancellation), and what to say when it fails: always words, never the database's own message.
const LOST = /failed to fetch|network|load failed/i;

// say: the page's words for a known refusal (it returns an unknown error's message as it is)
export function requestProblem(error, say) {
  const raw = String(error?.message ?? error ?? "");
  // no answer came back: the request may be stored, so it isn't called failed
  if (LOST.test(raw)) {
    return { unsure: true, message: "The connection dropped, so your request may or may not have been sent. Look at Your requests, under Help and support, before you try again." };
  }
  const words = say(error);
  return { unsure: false, message: words && words !== raw ? words : "Your request wasn't sent. What you typed is still here. Try again." };
}

// call(name, args): the client's rpc, answering { data, error }
export async function sendRequest(call, args, say) {
  let answer;
  try { answer = await call("zella_business_request", args); }
  catch (thrown) { answer = { error: thrown }; }
  if (answer.error) {
    const { message, unsure } = requestProblem(answer.error, say);
    throw Object.assign(new Error(message), { unsure });
  }
  return answer.data;
}
