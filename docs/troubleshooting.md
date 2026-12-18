# Troubleshooting

| You see | Likely cause | Fix |
|---|---|---|
| The session knows nothing about your vault | `vault_path` is empty, wrong, or the folder has no `.obsidian` | Set it in `/plugin`, then start a new session. |
| "Promises: not set up yet" | No `promises.json` | `/promise-keeper:promises init`. |
| "No promises config at ..." | `promises_file` points somewhere else | Fix or clear `promises_file`. |
| A promise shows missed though you wrote the note | The keep was never recorded, or the note fails the definition of kept (wrong path, missing heading, too few lines) | `/promise-keeper:promises` shows the reason; fix the note and record the keep. |
| "Refused: ... personal ..." | A personal-class promise or personally tagged text bound for a team or public vault | Working as designed. Change the text or the promise's class. |
| "Refused: ... -SignedOffBy ..." | The promise needs your yes before a shared write | Say yes when Claude asks. |
| A promise reads "broken" | Missed three periods in a row | Renegotiate (change cadence or scope) or archive it. |
| Chief of Staff commands do nothing | The bundle is off | `/promise-keeper:promises bundle chief-of-staff on`. |
| Two nudges at the end of a session | obsidian-vault is still installed | See [Moving from obsidian-vault](migration.md). |
| "running scripts is disabled on this system" | Execution policy | The hooks pass `-ExecutionPolicy Bypass`; if your organization blocks that, ask your administrator. |

Filing an issue: use the bug form, and leave out note text and paths.
