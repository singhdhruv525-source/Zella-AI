# 23 Dec 2026: an owner's identity uploads get a daily limit

- `sql/zella_owner_identity_upload_limit.sql` (built, **not applied**): 10 upload links a day for each owner and business; the screen says so in
  words (`UPLOAD_LIMIT`). Database first, then `owner-onboarding`, then the web app.
- **Lesson:** `owner-onboarding` runs its check twice for each file, for the link and to confirm. The self sign-up check counts both, so its "10 a
  day" is really five files. The owner's limit counts only the link.
- Still without a daily limit: logos and profile photos in the public `brand-assets` bucket (no count at all, 2 MB each) and customer record
  files (50 on each record).
