// The greeting callers hear, from the call path itself (zella_call_greeting: the approved opening, the receptionist's
// name, the recording sentence in the call's language while recording is on). Create Business step 4 shows it, so the
// preview and the call can't drift apart (CodeAnt 4920301762 on #831). A failure is null: the screen says it can't be
// shown, never a made-up greeting (NN-11).
type Rpc = { rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> };

export async function callerGreeting(server: Rpc, businessId: string, saved: string): Promise<string | null> {
  try {
    const { data, error } = await server.rpc("zella_call_greeting", { p_business_id: businessId, p_greeting: saved.trim() ? saved : null });
    if (error || typeof data !== "string" || !data.trim()) return null;
    return data;
  } catch {
    return null;
  }
}
