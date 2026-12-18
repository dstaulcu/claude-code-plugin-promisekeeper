# Changelog

## Unreleased

- **Names that match Claude Duet.** A promise waiting for your yes is now **suggested** (was proposed), a finished one is **archived** (was retired), and the Chief of Staff "day view" is the **morning brief** (`/promise-keeper:morning-brief`, promise `cos-morning-brief`, heading `### Morning brief`). Old names still work, and `/promise-keeper:promises` reads older configs and ledgers as before; run `migrate` to rewrite the config at schema version 2.
- **A keep right after a miss counts.** When a miss and a keep were written in the same second, the report could show the promise as missed. It now follows the order the ledger lines were written.
- **Ledger lines and tag sources fixed.** Ledger lines now keep the time, event and id as separate fields (they were joined, so the report lost every keep), and team and core tags are found on machines whose temp folder uses a short path name.
- **Repo pages without a link are flagged.** Session start once again tells Claude when a repo's Tools page has no link to its remote yet.

- **Setup reads the vault you already have.** `/promise-keeper:promises init` now looks at your vault's layout first (Obsidian's own daily notes and templates settings, then your folders: daily notes, templates, tags, repo pages), fills in what it finds and asks only about what's missing. The new `discover` command shows what it found and which plugin settings differ from your vault, without changing anything.
- **Every tag is found.** The new `tags` command lists every tag in your tags folder at every level, including each team folder the Tag Registry Client imports and deeper folders, once each with where it came from (core, team, local). `-IncludeNotes` adds tags written in notes that have no page. Each session start now says how many tags there are and tells Claude to check this list before proposing a new tag.
- **Daily notes folder follows Obsidian.** When the daily notes setting points at a folder that isn't in your vault, the folder from Obsidian's own Daily notes settings is used instead.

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
