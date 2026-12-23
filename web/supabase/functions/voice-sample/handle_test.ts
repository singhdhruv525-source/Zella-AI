// The voice-sample function with the database, storage and Cartesia mocked: no real provider or storage call.
//   cd web/supabase/functions/voice-sample && deno test --no-lock --allow-env
import { assert, assertEquals, assertMatch } from "jsr:@std/assert@1";
import { handle } from "./index.ts";
import { presetText } from "./logic.ts";
import { RECEPTIONIST } from "../_shared/receptionistName.ts";
const EN = presetText("answer", "en", null), ES = presetText("answer", "es", null);

Deno.env.set("SUPABASE_URL", "http://db.test");
Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
Deno.env.set("SUPABASE_ANON_KEY", "anon-key");
const realFetch = globalThis.fetch;
const KATIE = "f786b574-daa5-4673-aa0c-cbe3e8534c02", DANIELA = "5c5ad5e7-1020-476b-8b91-fdcbe9cc313c";
const CHOICES = [
  { id: KATIE, name: "Katie", provider: "cartesia", language: "en", gender: "female" },
  { id: DANIELA, name: "Daniela", provider: "cartesia", language: "es", gender: "female" },
  { id: "burt", name: "Burt", provider: "11labs" },
  { id: "Elliot", name: "Elliot", provider: "vapi" },
];
const MP3 = new Uint8Array([0x49, 0x44, 0x33, 4, 0, 0, 0, 0, 0, 0]);
type Call = { url: string; method: string; headers: Record<string, string>; body: string };
type World = { signDown?: boolean; admin?: string | null; spaces?: unknown[]; stored?: Set<string>; limit?: boolean | null; settings?: Record<string, unknown>;
  provider?: (c: Call) => Response; userStatus?: number; signup?: unknown; signupStatus?: number };
const j = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status });

function mock(w: World, fn: (calls: Call[]) => Promise<void>) {
  return async () => {
    const calls: Call[] = [];
    const stored = w.stored ?? new Set<string>();
    globalThis.fetch = (async (input: string | URL, init: RequestInit = {}) => {
      const url = String(input);
      const c = { url, method: init.method ?? "GET", headers: (init.headers ?? {}) as Record<string, string>, body: typeof init.body === "string" ? init.body : "" };
      calls.push(c);
      if (url === "http://db.test/auth/v1/user") return w.userStatus ? j({}, w.userStatus) : j({ id: "u1" });
      if (url.endsWith("/rpc/zella_admin_role")) return j(w.admin ?? null);
      if (url.endsWith("/rpc/zella_my_workspaces")) return j(w.spaces ?? []);
      if (url.endsWith("/rpc/zella_signup_status")) return w.signupStatus ? j({}, w.signupStatus) : w.signup === undefined ? j({ message: "NOT_SIGNED_IN" }, 400) : j(w.signup);
      if (url.endsWith("/rpc/zella_rate_limit")) return j(w.limit === undefined ? true : w.limit);
      if (url.endsWith("/rpc/zella_voice_choices")) return j(CHOICES);
      if (url.endsWith("/rpc/zella_setting")) { const k = JSON.parse(c.body).p_key; return j(({ voice_samples_live: true, ...(w.settings ?? { voice_cartesia_model: "cm" }) } as Record<string, unknown>)[k] ?? null); }
      const sign = url.match(/^http:\/\/db\.test\/storage\/v1\/object\/sign\/voice-samples\/(.+)$/);
      if (sign && w.signDown) return j({ error: "unavailable" }, 503);
      if (sign) return stored.has(sign[1]) ? j({ signedURL: `/object/sign/voice-samples/${sign[1]}?token=t` }) : j({ error: "not_found" }, 400);
      const put = url.match(/^http:\/\/db\.test\/storage\/v1\/object\/voice-samples\/(.+)$/);
      if (put && c.method === "POST") { stored.add(put[1]); return j({ Key: put[1] }); }
      if (url.startsWith("https://")) {
        c.body = typeof init.body === "string" ? init.body : "";
        return w.provider ? w.provider(c) : new Response(MP3);
      }
      return j({ unexpected: url }, 599);
    }) as typeof fetch;
    try { await fn(calls); } finally { globalThis.fetch = realFetch; Deno.env.delete("CARTESIA_API_KEY"); }
  };
}
const call = (body: unknown, auth: string | null = "Bearer user-jwt") => handle(new Request("http://fn/voice-sample", { method: "POST", body: JSON.stringify(body),
  headers: { "content-type": "application/json", ...(auth ? { authorization: auth } : {}) } }));
const toProvider = (calls: Call[]) => calls.filter((c) => c.url.startsWith("https://"));
const B1 = "b1000000-0000-0000-0000-000000000001";
const MEMBER: World = { spaces: [{ id: B1, name: "Example Pipe Pros" }] };
const transcripts = (calls: Call[]) => toProvider(calls).map((c) => JSON.parse(c.body).transcript);

Deno.test("a member, first press: made once with Cartesia, stored privately, a signed link back", mock({ ...MEMBER }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  const r = await call({ voice_id: KATIE });
  assertEquals(r.status, 200);
  const out = await r.json();
  assertEquals(out.ok, true); assertEquals(out.expires_in, 300);
  assertMatch(out.url, new RegExp(`^http://db\\.test/storage/v1/object/sign/voice-samples/cartesia/${KATIE}-[0-9a-f]{8}\\.mp3\\?token=t$`));
  const sent = toProvider(calls);
  assertEquals(sent.length, 1);
  assertEquals(JSON.parse(sent[0].body).transcript, EN);
  assertEquals(JSON.parse(sent[0].body).model_id, "cm");
  const put = calls.find((c) => c.method === "POST" && /\/object\/voice-samples\//.test(c.url))!;
  assertEquals([put.headers["Content-Type"], put.headers.Authorization, put.headers["x-upsert"]], ["audio/mpeg", "Bearer server-key", "false"]);
  // the key goes only to the provider and never back
  assert(!JSON.stringify(out).includes("ck"));
  assertEquals(calls.filter((c) => JSON.stringify(c.headers).includes("ck") && !c.url.startsWith("https://api.cartesia.ai/")).length, 0);
}));

Deno.test("cached: only a signed link, no provider call", mock({ ...MEMBER, stored: new Set() }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  await call({ voice_id: DANIELA });
  const before = toProvider(calls).length;
  const r = await call({ voice_id: DANIELA });
  assertEquals((await r.json()).ok, true);
  assertEquals(toProvider(calls).length, before);
  assertEquals(JSON.parse(toProvider(calls)[0].body).transcript, ES);   // a Spanish voice says the Spanish line
}));

Deno.test("an active Zella Voice admin with no business may listen", mock({ admin: "support_admin" }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals((await (await call({ voice_id: KATIE })).json()).ok, true);
  assertEquals(transcripts(calls), [EN]);
  assertEquals(calls.some((c) => c.url.endsWith("zella_my_workspaces")), false);
}));

Deno.test("not signed in, the server key as a user, an expired sign in: refused before anything else", mock({ ...MEMBER }, async (calls) => {
  assertEquals((await call({ voice_id: KATIE }, null)).status, 401);
  assertEquals((await call({ voice_id: KATIE }, "Bearer server-key")).status, 401);
  assertEquals(calls.length, 0);
}));
Deno.test("an expired sign in: 401", mock({ ...MEMBER, userStatus: 401 }, async () => {
  assertEquals((await call({ voice_id: KATIE })).status, 401);
}));

Deno.test("signed in but neither a member nor an admin: 403, no provider or storage call", mock({ spaces: [], signup: { available: true, application: null } }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals((await call({ voice_id: KATIE })).status, 403);
  assertEquals(calls.some((c) => c.url.includes("/storage/") || c.url.startsWith("https://")), false);
}));

Deno.test("a voice not on the approved list is refused; a bad id never reaches anything", mock({ ...MEMBER }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  const r = await call({ voice_id: "someone-else" });
  assertEquals([r.status, (await r.json()).error], [400, "unknown_voice"]);
  const n = calls.length;
  assertEquals((await call({ voice_id: "../x" })).status, 400);
  assertEquals((await call({})).status, 400);
  assertEquals(calls.length, n);
  assertEquals(toProvider(calls).length, 0);
}));

Deno.test("a Vapi voice: not available, quietly", mock({ ...MEMBER }, async (calls) => {
  const r = await call({ voice_id: "Elliot" });
  assertEquals([r.status, await r.json()], [200, { ok: false, state: "not_available" }]);
  assertEquals(calls.some((c) => c.url.includes("/storage/")), false);
}));

Deno.test("an ElevenLabs voice (burt): not available, nothing asked of any provider (Cartesia only, D-335)", mock({ ...MEMBER }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals(await (await call({ voice_id: "burt" })).json(), { ok: false, state: "not_available" });
  assertEquals(toProvider(calls).length, 0);
}));

Deno.test("storage can't sign right now: try again, and no new paid request for a sample that may exist", mock({ ...MEMBER, signDown: true }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals((await call({ voice_id: KATIE })).status, 503);
  assertEquals(toProvider(calls).length, 0);
}));

Deno.test("voice_samples_live off: a stored sample still plays, nothing new is made", mock({ ...MEMBER, settings: { voice_cartesia_model: "cm", voice_samples_live: false }, stored: new Set() }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals(await (await call({ voice_id: KATIE })).json(), { ok: false, state: "not_available" });
  assertEquals(toProvider(calls).length, 0);
}));
Deno.test("voice_samples_live off but the sample is stored: it plays", async () => {
  const stored = new Set<string>();
  await mock({ ...MEMBER, stored }, async () => { Deno.env.set("CARTESIA_API_KEY", "ck"); await call({ voice_id: KATIE }); })();
  await mock({ ...MEMBER, stored, settings: { voice_cartesia_model: "cm", voice_samples_live: false } }, async (calls) => {
    assertEquals((await (await call({ voice_id: KATIE })).json()).ok, true);
    assertEquals(toProvider(calls).length, 0);
  })();
});
Deno.test("a model id with hyphens from settings is used as it is", mock({ ...MEMBER, settings: { voice_cartesia_model: "model-x-2" } }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals((await (await call({ voice_id: KATIE })).json()).ok, true);
  assertEquals(JSON.parse(toProvider(calls)[0].body).model_id, "model-x-2");
}));

Deno.test("no provider key yet: not available, nothing stored", mock({ ...MEMBER }, async (calls) => {
  const r = await call({ voice_id: KATIE });
  assertEquals([r.status, await r.json()], [200, { ok: false, state: "not_available" }]);
  assertEquals(toProvider(calls).length, 0);
}));

Deno.test("no Cartesia model in settings: not available", mock({ ...MEMBER, settings: {} }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals((await (await call({ voice_id: KATIE })).json()).state, "not_available");
  assertEquals(toProvider(calls).length, 0);
}));

Deno.test("the provider refuses the key: not available; fails or sends something not audio: try again, nothing stored", async () => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  await mock({ ...MEMBER, provider: () => j({ error: "bad key" }, 401) }, async () => {
    Deno.env.set("CARTESIA_API_KEY", "ck");
    assertEquals((await (await call({ voice_id: KATIE })).json()).state, "not_available");
  })();
  for (const provider of [() => j({}, 500), () => j({ error: "x" })]) {
    await mock({ ...MEMBER, provider }, async (calls) => {
      Deno.env.set("CARTESIA_API_KEY", "ck");
      assertEquals((await call({ voice_id: KATIE })).status, 503);
      assertEquals(calls.some((c) => c.method === "POST" && /\/object\/voice-samples\//.test(c.url)), false);
    })();
  }
});

Deno.test("over the rate limit: 429; the counter down: 503; both before the list or the provider", async () => {
  for (const [limit, status] of [[false, 429], [null, 503]] as const) {
    await mock({ ...MEMBER, limit }, async (calls) => {
      Deno.env.set("CARTESIA_API_KEY", "ck");
      const r = await call({ voice_id: KATIE });
      assertEquals(r.status, status);
      if (status === 429) assertEquals((await r.json()).limit, "samples");   // the per person and per voice limits
      assertEquals(calls.some((c) => c.url.endsWith("zella_voice_choices") || c.url.startsWith("https://")), false);
    })();
  }
});

Deno.test("limits are per person and per person and voice", mock({ ...MEMBER, stored: new Set() }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  await call({ voice_id: KATIE });
  const keys = calls.filter((c) => c.url.endsWith("zella_rate_limit")).map((c) => JSON.parse(c.body).p_key);
  assertEquals(keys, ["voice-sample:user:u1", `voice-sample:voice:u1:${KATIE}`]);
}));

Deno.test("method and body checks", mock({ ...MEMBER }, async () => {
  assertEquals((await handle(new Request("http://fn/voice-sample", { method: "GET" }))).status, 405);
  assertEquals((await handle(new Request("http://fn/voice-sample", { method: "POST", body: "{", headers: { authorization: "Bearer u" } }))).status, 400);
  assertEquals((await handle(new Request("http://fn/voice-sample", { method: "POST", body: "x".repeat(5000), headers: { authorization: "Bearer u" } }))).status, 413);
}));

// the preview lines (owner, 21 Dec 2026)
Deno.test("every preview line: its own text, made once per voice, {business} from the member's business", mock({ ...MEMBER, stored: new Set() }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  for (const line of ["answer", "customer_service", "booking", "sales", "emergency", "after_hours"] as const) {
    assertEquals((await (await call({ voice_id: KATIE, line, business_id: B1 })).json()).ok, true, line);
  }
  assertEquals(transcripts(calls), [
    `Thanks for calling Example Pipe Pros, this is ${RECEPTIONIST}. How can I help you today?`,
    presetText("customer_service", "en", null), presetText("booking", "en", null),
    "Thanks for your interest in Example Pipe Pros. Can I ask a couple of quick questions so we can give you an exact quote?",
    presetText("emergency", "en", null), presetText("after_hours", "en", null)]);
  const n = toProvider(calls).length;
  await call({ voice_id: KATIE, line: "sales", business_id: B1 });
  assertEquals(toProvider(calls).length, n);   // cached
}));
Deno.test("no business named, or one the person isn't in: your business", mock({ ...MEMBER }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  await call({ voice_id: KATIE, line: "answer" });
  await call({ voice_id: KATIE, line: "sales", business_id: "b2000000-0000-0000-0000-000000000002" });
  assertEquals(transcripts(calls), [EN, presetText("sales", "en", null)]);
}));
Deno.test("a Spanish voice says the Spanish twin", mock({ ...MEMBER }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  await call({ voice_id: DANIELA, line: "booking" });
  assertEquals(transcripts(calls), [presetText("booking", "es", null)]);
}));
Deno.test("an unknown line key: 400 before anything else", mock({ ...MEMBER }, async (calls) => {
  assertEquals((await call({ voice_id: KATIE, line: "shout" })).status, 400);
  assertEquals(calls.length, 0);
}));

// a person signing up (sql/zella_self_signup.sql)
Deno.test("sign-up switched off: an applicant no longer hears samples", mock({ signup: { available: false, application: { status: "business_saved" } } }, async () => {
  assertEquals((await call({ voice_id: KATIE })).status, 403);
}));

for (const st of ["declined", "refunded", "abandoned", "approved", "live"]) {
  Deno.test(`a ${st} application can't hear samples`, mock({ signup: { available: true, application: { status: st } } }, async () => {
    assertEquals((await call({ voice_id: KATIE })).status, 403);
  }));
}

Deno.test("a failed sign-up status call is try again, not a refusal", mock({}, async () => {
  const r = await call({ voice_id: KATIE });
  assert(r.status >= 500, `got ${r.status}`);
}));

Deno.test("someone signing up may listen; their business's name is used", mock({ signup: { available: true, application: { status: "business_saved", business: { name: "Example Salon" } } } }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  assertEquals((await (await call({ voice_id: KATIE })).json()).ok, true);
  assertEquals(transcripts(calls), [`Thanks for calling Example Salon, this is ${RECEPTIONIST}. How can I help you today?`]);
}));
Deno.test("signed in with no business, no admin role and no sign-up: 403", async () => {
  for (const w of [{ signup: { available: true, application: null } }] as World[]) {
    await mock(w, async (calls) => {
      Deno.env.set("CARTESIA_API_KEY", "ck");
      assertEquals((await call({ voice_id: KATIE })).status, 403);
      assertEquals(toProvider(calls).length, 0);
    })();
  }
});

// Write your own (owner, 21 Dec 2026: yes, with limits)
Deno.test("Write your own: the person's line, cached by its hash, the text never logged", mock({ ...MEMBER, stored: new Set() }, async (calls) => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  const logged: unknown[] = []; const err = console.error, log = console.log;
  console.error = (...a: unknown[]) => { logged.push(a); }; console.log = (...a: unknown[]) => { logged.push(a); };
  try {
    const r = await call({ voice_id: KATIE, line: "custom", text: "Hi, thanks for calling the best salon in town!" });
    assertEquals((await r.json()).ok, true);
  } finally { console.error = err; console.log = log; }
  assertEquals(transcripts(calls), ["Hi, thanks for calling the best salon in town!"]);
  assert(!JSON.stringify(logged).includes("best salon"));
  const put = calls.find((c) => c.method === "POST" && /\/object\/voice-samples\//.test(c.url))!;
  assert(!put.url.includes("salon"));   // stored by hash, never by text
  const keys = calls.filter((c) => c.url.endsWith("zella_rate_limit")).map((c) => JSON.parse(c.body));
  assertEquals(keys.slice(2).map((k) => [k.p_key, k.p_max, k.p_window_seconds]), [["voice-sample:custom:60:u1", 1, 60], ["voice-sample:custom:86400:u1", 5, 86400]]);
}));
Deno.test("Write your own: refused lines come back in words, before any provider or counter", async () => {
  for (const [text, reason] of [["", "empty"], ["x".repeat(121), "too_long"], ["see example.com", "link"], ["Call 512 555 0142", "phone_number"], ["<b>", "characters"], ["your password", "not_allowed"]]) {
    await mock({ ...MEMBER }, async (calls) => {
      const r = await call({ voice_id: KATIE, line: "custom", text });
      const out = await r.json();
      assertEquals([r.status, out.error, out.reason], [400, "custom_refused", reason], text);
      assert(typeof out.message === "string" && out.message.length > 0);
      assertEquals(calls.length, 0);
    })();
  }
});
Deno.test("Write your own: over 5 a day, in words", mock({ ...MEMBER }, async () => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  let n = 0;
  globalThis.fetch = ((orig) => (async (input: string | URL, init?: RequestInit) => {
    if (String(input).endsWith("/rpc/zella_rate_limit")) { const k = JSON.parse(String(init?.body)).p_key; n++; return j(!k.startsWith("voice-sample:custom:86400")); }
    return orig(input, init);
  }) as typeof fetch)(globalThis.fetch);
  const r = await call({ voice_id: KATIE, line: "custom", text: "Hello there" });
  const body = await r.json();
  assertEquals([r.status, body.message, body.limit], [429, "You've used your 5 custom previews for today.", "custom_day"]);
  assert(n >= 4);
}));
Deno.test("Write your own: one a minute, in words", mock({ ...MEMBER }, async () => {
  Deno.env.set("CARTESIA_API_KEY", "ck");
  globalThis.fetch = ((orig) => (async (input: string | URL, init?: RequestInit) => {
    if (String(input).endsWith("/rpc/zella_rate_limit")) return j(!JSON.parse(String(init?.body)).p_key.startsWith("voice-sample:custom:60:"));
    return orig(input, init);
  }) as typeof fetch)(globalThis.fetch);
  const r = await call({ voice_id: KATIE, line: "custom", text: "Hello there" });
  const body = await r.json();
  assertEquals([r.status, body.message, body.limit], [429, "One custom preview a minute. Try again in a moment.", "custom_minute"]);
}));
Deno.test("Write your own needs voice_samples_live, even for a line made before", async () => {
  const stored = new Set<string>();
  await mock({ ...MEMBER, stored }, async () => { Deno.env.set("CARTESIA_API_KEY", "ck"); await call({ voice_id: KATIE, line: "custom", text: "Hello there" }); })();
  assertEquals(stored.size, 1);
  await mock({ ...MEMBER, stored, settings: { voice_cartesia_model: "cm", voice_samples_live: false } }, async (calls) => {
    Deno.env.set("CARTESIA_API_KEY", "ck");
    assertEquals(await (await call({ voice_id: KATIE, line: "custom", text: "Hello there" })).json(), { ok: false, state: "not_available" });
    assertEquals(calls.some((c) => c.url.includes("/storage/")), false);
  })();
});
Deno.test("Write your own: a refused request never uses up the custom previews (CodeAnt #918)", async () => {
  const customKeys = (calls: Call[]) => calls.filter((c) => c.url.endsWith("zella_rate_limit")).map((c) => JSON.parse(c.body).p_key).filter((k: string) => k.startsWith("voice-sample:custom:"));
  // a voice that isn't Cartesia, a voice not on the list, voice_samples_live off, no provider key: none counts
  await mock({ ...MEMBER }, async (calls) => {
    Deno.env.set("CARTESIA_API_KEY", "ck");
    assertEquals((await (await call({ voice_id: "burt", line: "custom", text: "Hello there" })).json()).state, "not_available");
    assertEquals(customKeys(calls), []);
  })();
  await mock({ ...MEMBER }, async (calls) => {
    Deno.env.set("CARTESIA_API_KEY", "ck");
    assertEquals((await call({ voice_id: "9f000000-0000-4000-8000-000000000000", line: "custom", text: "Hello there" })).status, 400);
    assertEquals(customKeys(calls), []);
  })();
  await mock({ ...MEMBER, settings: { voice_cartesia_model: "cm", voice_samples_live: false } }, async (calls) => {
    Deno.env.set("CARTESIA_API_KEY", "ck");
    assertEquals((await (await call({ voice_id: KATIE, line: "custom", text: "Hello there" })).json()).state, "not_available");
    assertEquals(customKeys(calls), []);
  })();
  await mock({ ...MEMBER }, async (calls) => {
    assertEquals((await (await call({ voice_id: KATIE, line: "custom", text: "Hello there" })).json()).state, "not_available");
    assertEquals(customKeys(calls), []);
  })();
  // a request that passes every check counts once each for the minute and the day
  await mock({ ...MEMBER }, async (calls) => {
    Deno.env.set("CARTESIA_API_KEY", "ck");
    assertEquals((await (await call({ voice_id: KATIE, line: "custom", text: "Hello there" })).json()).ok, true);
    assertEquals(customKeys(calls), ["voice-sample:custom:60:u1", "voice-sample:custom:86400:u1"]);
  })();
});
