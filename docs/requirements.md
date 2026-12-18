# Requirements and where they are met

Promise Keeper was specified in a requirements draft dated 2026-12-17: one Claude Code plugin that keeps **promises** (standing commitments to keep a kind of knowledge current, in a named vault, for a named audience), merging the obsidian-vault plugin's vault rules with the Chief of Staff working style, with Chief of Staff as an opt-in bundle.

**About this copy.** The draft says to maintain the code in the work copy only and keep home to vault conventions. On 2026-12-17 the owner asked for a home copy as well, so this repository exists. Changes worth carrying either way should be made in one copy and ported to the other.

## Traceability

| Id | Requirement | Where it is met | Test |
|---|---|---|---|
| R1 | Vault schema | `skills/vault/` and `references/` | |
| R2 | Look in the vault first | `skills/vault/SKILL.md`; the SessionStart context says so | Hooks: "look in the vault first" |
| R3 | Daily notes as work happens | `skills/vault/references/daily-notes.md`, the `daily-notes` promise, the Stop nudge | Hooks, Promises |
| R4 | "addendum N" / "revision N", no parentheses | `skills/vault/references/note-formats.md` | |
| R5 | Tags on every write | `skills/vault/references/tags.md` | |
| R6 | One config of promise entries | `promises.json`, `Read-PkConfig`, `Test-PkPromiseEntry` | Promises: init, schema |
| R7 | Many vaults, routing to more than one | `vaults` array, `promise.vaults[]`, `Invoke-PkVerify` and `Invoke-PkAppend` per vault | Promises |
| R8 | `/promise` adds, lists, pauses, archives | `/promise-keeper:promises` and the `promise` skill; engine `add`, `list`, `set-state` | Promises: add, pause, archive |
| R9 | Keep on each relevant event | `cadence`/`events`, `due`, the `promise` skill | Promises: due, keep |
| R10 | Read back every write | `Invoke-PkKeep`, `Invoke-PkAppend` | Promises: forced write failure |
| R11 | Promise report | `report` (markdown, json, brief) | Promises: report |
| R12 | Bundle off until enabled | `bundles.chief-of-staff.enabled: false`; skills check status | Promises, Hooks: bundle off |
| R13 | Draft for an audience | `skills/audience-draft/` | |
| R14 | Say what came from the vault | `skills/audience-draft/` | |
| R15 | Morning brief, follow-ups, slipping | `bundles/chief-of-staff/bundle.json`, `skills/morning-brief/` | Promises: bundle |
| 12a | Promisor and promisee | contract fields | Promises |
| 12b | Testable definition of kept | `kept.check`, `Test-PkKeptCheck` | Promises: definition fails |
| 12c | Cadence or trigger | `cadence`, `events`, `Get-PkPeriod` | Promises: health |
| 12d | Lifecycle, logged with who and when | `state`, `history`, `Set-PkState`; kept/missed/broken/renegotiated derived from the ledger | Promises: pause, resume, archive |
| 12e | Evidence; no evidence, not kept | ledger `sha`; `Get-PkPeriodStatus` ignores kept lines without one | Promises: kept without evidence |
| 12f | Append-only ledger | `Add-PkLedgerLine` | Promises: ledger append-only |
| 12g | Misses in the next first reply, with a fix | SessionStart context, `Format-PkBrief`, `fix`; broken after 3 | Hooks, Promises |
| 12h | Renegotiate keeping history | `Update-PkTerms` | Promises: renegotiate |
| 12i | Privacy class and routing | `class`, `Test-PkRouting`, `Find-PkPersonalTag` | Promises: refused routes |
| 12j | Dependencies, at risk | `dependsOn`, `AtRisk` in the report | Promises: health |
| 12k | Versioned schema | `schemaVersion`, `Update-PkConfigSchema`, `migrate` | Promises: migrate |
| 12l | Templates and bundles | `bundles/`, `Set-PkBundle` | Promises: bundle |
| 12m | Health: 7 and 30 days, last kept, open misses | `Get-PkHealth`, report rows | Promises: health |
| 12n | Sign-off before team writes | `requiresSignoff`, `-SignedOffBy` | Promises: sign-off refused |
| R16 | Nothing personal in a team vault | routing plus personal tags | Promises |
| R17 | Attribution on team writes | attribution comment, ledger `by` | Promises |
| R18 | Re-read, append, never overwrite | `Invoke-PkAppend` | Promises |
| NF | Windows first, no Node, no secrets, offline, base layer alone | PowerShell 5.1 only; no network calls | CI on windows-latest |

## Acceptance checks

| Check | How it is shown |
|---|---|
| A fresh session answers about a project from the vault unprompted | SessionStart context plus the `vault` skill; checked by hand in a session. |
| `/promise` adds an entry and the next event writes to the right vault | `Test-Promises.ps1` (add, due, append to the team vault). |
| A forced write failure shows as missed | `Test-Promises.ps1` (target folder is a file). |
| Bundle off: no Chief of Staff behavior | `Test-Promises.ps1`, `Test-Hooks.ps1`. |
| A team-vault promise never writes a personal note | `Test-Promises.ps1` (class and tag refusals). |
| Every keep has evidence; none means missed | `Test-Promises.ps1`. |
| Renegotiating keeps the old terms | `Test-Promises.ps1`. |

## Open questions, as answered in 0.1.0

- **Report command:** `/promise-keeper:promises` (no argument or `report`).
- **Chief of Staff defaults:** morning brief, follow-ups, what's slipping.
- **Where team vaults live, who writes:** any folder listed in `promises.json` with `scope: team`; writes need the promisor's sign-off by default.
- **"promise" as a Tag Registry facet:** not decided; the ledger is tagged `project/promise-keeper` and `type/ledger`.
- **Not yet ported:** obsidian-vault's Node.js commands (chores, digest, grooming, archive, setup, colleagues, doctor).

## From user sessions, Dec 17

| Issue | Where it is handled | Checked by |
|---|---|---|
| Setup should read an existing vault's layout, pre-fill what matches and ask only about gaps | `discover` (`Find-PkVaultSchema`: Obsidian's own `.obsidian` settings first, then the folders and notes); `init` uses it; the `promises` skill asks only about what `discover` lists as missing | `Test-Promises.ps1` (set-up vault: no gaps; bare vault: gaps listed) |
| Tag listing misses registry team tags and deeper levels | `tags` (`Get-PkTagIndex`): walks the whole tags folder recursively, one entry per tag with its sources (core, team:&lt;name&gt;, local, used); the SessionStart hook counts them; the tags reference uses it | `Test-Promises.ps1`, `Test-Hooks.ps1` |
| A bootstrap that installs Promise Keeper and what it depends on | Not in this repo yet: drafted as an issue for the owner to build | n/a |
