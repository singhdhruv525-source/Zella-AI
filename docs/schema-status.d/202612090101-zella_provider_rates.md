| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_provider_rates.sql` | Provider rates for the owner and the partner only (AP10): `zella_provider_rates`, `zella_provider_rate_add`, `zella_voice_usage` (no money keys for other admins) | Three functions; `voice_pricing` grants unchanged (later contract step); **built, not applied**; tests `tests/aiphone_provider_rates/run.sh` (20 checks) |
