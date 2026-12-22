// Zella Voice - Resend gave no clear answer (ARC-4): null when it did, otherwise whether to hold and how long to wait. Every
// try carries the same Idempotency-Key, kept 24 hours by Resend, so asking again returns the first answer and sends nothing
// twice. No HTTP answer, a 5xx, a 408 or a success with no id: ask again. 409 concurrent: the first is still running, ask
// again soon. 409 invalid: the same key with another email, which our frozen email never is, so a person looks.
function resendUnsure(answer) {
  const status = Number(answer.statusCode);
  const b = answer.body && typeof answer.body === 'object' ? answer.body : {};
  if (!(Number.isFinite(status) && status >= 100)) return { hold: false, retry: 15, reason: 'No answer from the email provider (timed out); the email may have been sent.' };
  if (status === 409 && b.name === 'invalid_idempotent_request') return { hold: true, retry: 15, reason: 'The email provider refused to compare this try with the first one (409); the first may have been sent.' };
  if (status === 409) return { hold: false, retry: 5, reason: 'The email provider is still working on the first try (409).' };
  if (status >= 500 || status === 408 || (status >= 200 && status < 300 && !b.id)) return { hold: false, retry: 15, reason: 'No clear answer from the email provider (' + status + '); the email may have been sent.' };
  return null;
}
