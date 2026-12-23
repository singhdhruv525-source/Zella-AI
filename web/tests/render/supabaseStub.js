// Stands in for src/supabase.js in the render tests: no network; rpc answers with what the test set.
export const supabase = {
  rpc: async () => ({ data: null, ...globalThis.__answer }),
  auth: { getSession: async () => ({ data: { session: null } }), onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) },
};
