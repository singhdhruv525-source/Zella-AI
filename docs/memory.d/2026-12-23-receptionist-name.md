# The receptionist's starting name (23 Dec 2026)

- D-365: Siva replaces Ava. Built, not applied or deployed. One constant for the screens, one for the edge functions, a test
  that keeps them the same and refuses a name written anywhere else in product text.
- Lesson: `sql/seed/zella_help_articles_seed.sql` is in `sql/MANIFEST`, so it is an applied file. The help library's build script
  used to rewrite it; it now writes only the bundled library, and a test pins the seed.
- Not touched: each business's own name, decision quotes, notes and approved mock-ups.
- The name is spoken by the voice provider from its spelling; nothing sets a pronunciation.
