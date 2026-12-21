# 21 Dec 2026: one split sign in for everyone

- The owner saw the self sign-up mock-up's account screen (a dark panel on the left, the form on the right) and said it
  "should be for everyone": admin sign in and every other sign in. The empty dark space gets the Zella Voice logo and a
  demo of Zella Voice.
- Built on `claude/auth-split-signin`: `web/src/auth/AuthSplit.jsx`, `LiveCallDemo.jsx` and `authSplit.css`. The
  business sign in pages (`BusinessAuth.jsx`: sign in, forgot password, the email link pages, the authenticator code)
  and the Zella Voice admin sign in (`App.jsx`) sit on it.
- Layout and wording only. Every sign in call, the authenticator steps and the admin access checks are the same, pinned
  by `web/tests/authSplitSignin.test.mjs`. No sign in page offers to create an account; self sign-up is its own build,
  waiting on the owner's approval of its mock-ups.
- Plain CSS with the shared tokens rather than the kit's Tailwind stylesheet, because sign in pages ship without it
  (UX-22).
