// The session to use after the sign in library announces one. When only the person's saved look changed (appearance.js
// keeps it in the account's metadata), the current one is kept, so nothing starts again. A new token, person, email, name
// or two step factor is always taken over.
const identity = ({ access_token: token, user }) => {
  const { updated_at: _at, user_metadata: { zella_appearance: _look, ...metadata } = {}, ...rest } = user ?? {};
  return JSON.stringify([token, rest, metadata]);
};
export const keepSession = (current, next) => (current && next && identity(current) === identity(next) ? current : next);
