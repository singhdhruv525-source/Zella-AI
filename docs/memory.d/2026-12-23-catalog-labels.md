# 23 Dec 2026: every audit action and alert kind has a label again

- The drift check (`node tests/catalog/drift_test.mjs`, part of `npm run lint` in `web`) had 59 problems on main. The signup work
  labels 12 alerts; this adds the other missing labels, and the prefixes `help_article.`, `signup.` and `support_chat.` with every
  name built under them.
- `provider_usage.ts` returned an audit row's action in a form the check reads as a name being written. It is written
  differently now; the answer is the same.
- **Lesson:** a pull request that writes a new audit action or alert kind adds its label in the same change (PLT-08).
