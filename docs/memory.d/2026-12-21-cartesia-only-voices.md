# 21 Dec 2026: Cartesia voices only (D-335)

- The owner uses Cartesia, not ElevenLabs. Production still defaulted every call to "Burt", an ElevenLabs voice through
  Vapi, and listed 15 ElevenLabs voices; no business had chosen a voice. The owner chose Cartesia only, with Katie as the
  default.
- `sql/zella_cartesia_only_voices.sql` (built, not applied; key 202612211700) changes the settings with exact guards and an
  exact rollback, and refuses anything but Cartesia from then on. It needs the owner's approval of this exact change at
  deploy, the Cartesia key saved in Vapi's dashboard first, and one approved test call.
- ElevenLabs is removed from `voice-sample`, the voice picker, the Providers page and the server's provider checks.
- `voice-sample` gained preview lines (answer, customer service, booking, sales, emergency, after hours; English and
  Spanish; naming the business) and Write your own (120 characters, 5 a day, 1 a minute, behind `voice_samples_live`, the
  text never logged). People signing up may listen too.
- Lesson: the isolated test server's default collation is C.UTF-8, so `sql/baseline/restore.sh` refuses its default C
  check; run the SQL suites with `ZPG_COLLATION=icu:und` (production's sort order) here.
- Spanish default: Daniela (owner, 21 Dec 2026), used once the language follows the caller (D-251).

## CodeAnt on #918 (21 Dec 2026)
- The Cartesia-only guard also refuses an empty approved list, a list without the default voice, a list that drops a
  voice a business uses, and a business voice that isn't on the list (`CARTESIA_ONLY`). File md5 now
  `f8240201bf8d31cbea6ba1cacf98bdf0`; the rollback is unchanged. SQL suite 23/0 (BEFORE=1 7/16; on the previous file
  15/8).
- voice-sample counts a person's custom previews only after every check has passed (an approved Cartesia voice,
  `voice_samples_live` on, the provider key set), so a refused request never uses one up.
- The voice picker passes the preview line, the custom text and the business to voice-sample (`sampleRequest`);
  Settings > Voice and Create Business pass their business, so the sample says its name.
