# Changelog

## 0.1.0

The first version of Promise Keeper: the vault rules of the obsidian-vault plugin and the Chief of Staff working style, merged into one plugin built around promises you can check.

- **Base layer (always on).** The vault rules carried over from obsidian-vault: look in the vault first, log the day as work happens, file to-dos, tag every write with your facets, keep a page per repo, and the conflict rule ("addendum N" and "revision N", never parentheses). `/promise-keeper:log-session` logs a session on demand.
- **Promises.** A promise is a contract in `Promises/promises.json`: promisor, promisee, privacy class, target vaults, cadence or trigger, a testable definition of kept, a one-step fix, dependencies, sign-off and a schema version. States: proposed, active, paused, retired, with every change in its history.
- **Ledger and evidence.** Each keep or miss is one line in `Promises/Promise Ledger.md`, append only. A keep reads the note back, runs the definition of kept and records a short hash; a keep with no evidence counts as missed.
- **Report and health.** `/promise-keeper:promises` lists each promise as kept, due, missed or not due, with evidence links, kept rate over 7 and 30 days, open misses, at-risk dependents and broken promises (three misses in a row).
- **Misses surface.** The SessionStart hook puts open misses, with their fix, into the first reply of the next session.
- **Team vaults.** Routing by class (a personal promise never reaches a team vault), personal-tag refusal, re-read and append for shared notes, attribution, and the promisor's sign-off before a team write.
- **Chief of Staff bundle, off by default.** `/promise-keeper:promises bundle chief-of-staff on` adds three promises (day view, follow-ups, what's slipping) and the `day-view` and `audience-draft` skills; off pauses them and keeps their history.
- **Windows first.** Hooks and the engine are Windows PowerShell 5.1 with no Node.js and no network calls. Tests: `tests/Test-Promises.ps1` and `tests/Test-Hooks.ps1`, run in CI on `windows-latest`.
- Not carried over yet from obsidian-vault: chores, morning, digests, tag and backlog grooming, archive, vault setup, colleagues and doctor. See `docs/migration.md`.
