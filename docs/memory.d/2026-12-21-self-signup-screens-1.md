# 21 Dec 2026: self sign-up, screens 1 to 7 built (not deployed)

- The owner approved the round 4 mock-ups (D-333) and asked to build the screens: `web/src/signup/` at `/signup`, with
  the welcome, account (the shared split sign-in layout), how Ava handles your calls, business, Teach Ava, voice, plan
  and review. Each page asks `zella_signup_status` where the person is and opens the furthest step the server allows;
  every save goes through the applicant functions of `sql/zella_self_signup.sql`. While `self_signup_live` is off,
  every page says "Signups open soon".
- New edge function `signup-check`: whether sign-up is open; the existing-email check (D-333) only after Cloudflare
  Turnstile verifies the bot check token (`TURNSTILE_SECRET_KEY`; without it the screen goes straight to the code); and,
  for a signed in person, the voices, the calls consent text, the industries and the current price list (the browser
  can't read those tables). `voice-sample` now also lets a person with an open sign-up hear samples.
- The voice cards gained the owner's preview line menu (like Cartesia's Voice Library): Answering calls (default),
  Customer service, Booking, Sales, Emergency, After hours, then "Write your own" (120 characters, 5 custom previews a
  day). It is a `preview` prop on `VoiceSelect`, on in sign-up and off in Settings > Voice and Create Business. The
  voice-sample function on this branch ignores `line` (it plays its usual sample) and doesn't read your own words, so
  "Write your own" says "available soon" until claude/cartesia-only-voices merges.
- Honest gaps, said on screen: Zella Voice can't read a website during sign-up yet (the reader runs for live businesses
  only); "Try it" opens after approval (no made-up answers); the receptionist's name and greeting aren't saved by part 1.
- Lesson: the isolated test server's default collation is C.UTF-8 after a container restart, so
  `tests/self_signup/run.sh` restores with `ZPG_COLLATION=icu:und` (production's sort order); it passes 78/0 that way.
