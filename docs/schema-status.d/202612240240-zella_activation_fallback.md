| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_activation_fallback.sql` | **Built, not applied.** 23 Dec 2026 (D-228, UX-1): the go live checklist (`zella_activation_checks`) has one more item, "A fallback number a person answers", by the function that refuses going live without one. Before, every item could be ticked and going live was then refused. Exact rollback. Tests `tests/activation_fallback/run.sh` | No; one function replaced (archived) |
