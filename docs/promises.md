# Promises

The promise contract, how a promise is kept, and the engine that keeps the books. Users can start at [Concepts](concepts.md); this page is the reference.

## The contract

A promise is one entry in the `promises` array of `promises.json`:

```json
{
  "schemaVersion": 1,
  "id": "team-tools",
  "description": "Every tool I adopt gets a page in the team tool catalog.",
  "knowledgeType": "tool",
  "promisor": "Claude, for Pat",
  "promisee": "team",
  "class": "team",
  "vaults": ["team"],
  "folder": "Tools",
  "audience": "the team",
  "cadence": "event",
  "events": ["new-tool"],
  "kept": {
    "description": "Tools/<name>.md exists with type: tool and at least 2 lines.",
    "check": { "path": "Tools/*.md", "frontmatter": { "type": "tool" }, "minLines": 2 }
  },
  "template": "What it is, who uses it, how to start.",
  "fix": "Write the tool page from the README, then record the keep.",
  "dependsOn": ["personal-tools"],
  "requiresSignoff": null,
  "state": "active"
}
```

| Field | Meaning |
|---|---|
| `id` | Short kebab-case name. Never changes. |
| `description` | The promise in one plain sentence. |
| `knowledgeType` | What kind of knowledge it captures (daily-log, tool, decision, person, ...). |
| `promisor`, `promisee` | Who keeps it, and who it is kept for (`self`, a person, `team`, an audience). |
| `class` | `personal`, `team` or `public`: the most open vault it may reach. |
| `vaults`, `folder` | Which vaults (by name, from the top-level `vaults` list) and which folder it writes to. |
| `audience` | Who reads what it writes. |
| `cadence`, `events` | `daily`, `weekly`, `event` (with `events`) or `on-demand`. |
| `kept` | The definition of kept: a sentence and a `check` the engine runs (below). |
| `template` | How a write should look. |
| `fix` | The one step that repairs a miss. The next session's first reply shows it. |
| `dependsOn` | Ids of promises this one relies on. |
| `requiresSignoff` | `true`, `false`, or `null` for the default (below). |
| `bundle` | Set for promises a bundle added. |
| `channel` | The channel it is filed in. Default `main`. Change it with `move`. |
| `state` | `suggested`, `active`, `paused`, `archived`. Schema 1 said `proposed` and `retired`; those are read as the new names. |
| `history`, `createdAt` | Written by the engine: every change of state or terms, with who and when. |

### The definition of kept

`kept.check` can hold:

- `path`: where the note must be, relative to the vault. Tokens: `{date}` (2026-12-17), `{week}` (2026-W51), `{yyyy}`, `{MM}`. `*` matches any name.
- `contains`: text the note must contain (each item).
- `minLines`: at least this many lines of content after the frontmatter (not blank, not a heading).
- `frontmatter`: keys and the values they must have; `"*"` means any non-empty value.

## Keeping a promise

1. Claude writes the note the promise covers, following the vault rules and the promise's `template`.
2. Claude records the keep: `keep -Id <id> -Note <vault-relative path>`.
3. The engine reads the note back. If it is there and passes the check, it appends a **kept** line with a 12-character SHA-256 of the note. Otherwise it appends a **missed** line with the reason. Either way it says so.

For shared vaults Claude uses `append` instead: the engine checks routing and privacy, re-reads the note, appends the text with an attribution comment, reads it back and records the keep.

`verify` re-checks daily and weekly promises with a fixed path on their own, for a scheduled run.

## The ledger

`Promises/Promise Ledger.md` (the `ledger` field moves it). One line per event, append only:

```
- 2026-12-17T09:14:03-05:00 | kept | daily-notes | vault=personal | note=[[Daily Notes/2026-12-17]] | sha=3f9a1c0b7e22 | by=Pat
```

Empty fields are left out. Events: `kept`, `missed`, `due`, `created`, `activated`, `paused`, `resumed`, `archived` (`retired` in older ledgers), `renegotiated`, `bundle-enabled`, `bundle-disabled`. A `kept` line without a `sha` counts as missed. Never edit the ledger by hand; add a line with the engine instead.

## Status, health and misses

For the current period (today, this ISO week, or the last `due` for event promises) a promise is:

| Status | Meaning |
|---|---|
| kept | A kept line with evidence in this period. |
| due | Not kept yet, and the period isn't over. |
| missed | The period ended without a keep, or a miss was recorded. |
| not due | Event or on-demand promise with nothing pending. |

Health per promise: kept rate over the last 7 and 30 days, last keep, open misses. **Broken** = three missed periods in a row; the report suggests renegotiating or retiring. **At risk** = a promise it depends on is missed or broken.

A miss stays open until a later keep. The SessionStart hook passes open misses to the session, which raises them first, each with its `fix`.

## Routing, privacy and sign-off

- **Routing.** A promise may write to a vault only if the vault's scope is no more open than the promise's class (personal < team < public). A personal promise to a team vault is refused when it is added and when it writes.
- **Privacy.** Text bound for a non-personal vault that carries a tag in `personalTags` (default: health, family, home, finance, private, personal) is refused.
- **Merge safety.** Shared notes are re-read just before the write and appended to, never overwritten.
- **Attribution.** Each shared write and each ledger line names who kept it (`member_name`, else the Windows user) and when.
- **Sign-off.** With `requiresSignoff: null`, a promise needs the promisor's yes when its promisee isn't `self` or it writes to a non-personal vault. Claude asks, then passes `-SignedOffBy <name>`; without it the write is refused.

## Changing a promise

- `set-state -Id x -State paused|active|archived -Reason "..."`. Archived is final.
- `renegotiate -Id x -File changes.json -Reason "..."`: change any terms except the id, state and history. The old terms go into `history`.
- Suggested promises write nothing until made active.

## The engine

`plugins/promise-keeper/scripts/promises.ps1`. The SessionStart hook gives Claude the exact command line; by hand:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File <plugin>\scripts\promises.ps1 -Config "<vault>\Promises\promises.json" report
```

| Command | Arguments |
|---|---|
| `discover` | `-Vault <folder>` `[-Format markdown\|json]` (read-only: what the vault already has, settings that differ, what is missing) |
| `init` | `-Vault <folder>` `[-DailyNotesFolder <name>]` (without it: the setting if that folder exists, else what `discover` finds) |
| `tags` | `-Vault <folder>` `[-IncludeNotes]` `[-Format markdown\|json]` (every tag, every level of the tags folder, each with its source) |
| `list`, `show` | `[-Id <id>]` |
| `add` | `-File <promise.json>` |
| `set-state` | `-Id` `-State` `[-Reason]` |
| `renegotiate` | `-Id` `-File <changes.json>` `[-Reason]` |
| `due` | `-Id` `[-Detail]` (marks an event promise due) |
| `keep` | `-Id` `-Note <path>` `[-VaultName]` `[-SignedOffBy]` |
| `append` | `-Id` `-Note <path>` `-TextFile <file>` `[-VaultName]` `[-SignedOffBy]` |
| `miss` | `-Id` `[-Detail]` |
| `verify` | `[-Id]` |
| `report` | `[-Date yyyy-MM-dd]` `[-Format markdown\|json\|brief]` |
| `bundle` | `-Name chief-of-staff` `-Action enable\|disable\|status` |
| `groups`, `group-add`, `group-set` | `-Title` `[-Id]` (an id is made from the title when left out) |
| `channels` | `[-Format markdown\|json]` (each channel with its counts) |
| `channel-add` | `-Title` `[-Id]` `[-Group]` `[-Topic]` |
| `channel-set` | `-Id` `[-Title]` `[-Group <id>\|none]` `[-Topic]` `[-State active\|archived]` |
| `tasks` | `[-Channel]` `[-State]` `[-Format markdown\|json]` (resolved tasks older than 14 days are left out) |
| `task-add` | `-Title` `[-Channel]` `[-State]` `[-Due yyyy-MM-dd]` `[-Promise <id>]` `[-Detail <note>]` `[-WaitingOn]` |
| `task-set` | `-Id <task-N or N>` `[-State working\|ready\|stopped\|resolved]` `[-Detail]` `[-WaitingOn]` `[-Due]` `[-Promise]` `[-Title]` |
| `move` | `-Id <task or promise>` `-Channel` |
| `board` | `[-Action enable\|disable]` `[-Date]` (writes Home, Tasks and one page per channel; enable keeps them rebuilt) |
| `serve` | `[-Port <n>]` (default 8765) `[-NoOpen]` (a page in the browser for channels and tasks; 127.0.0.1 only, a new key each run, until Stop or Ctrl+C) |
| `migrate` | (brings `promises.json` to the current schema) |

All take `[-By <name>]`. Exit codes: 0 done, 1 usage or config problem, 2 refused (routing, privacy, sign-off), 3 missed.

## Bundles

A bundle is a folder under `plugins/promise-keeper/bundles/` with a `bundle.json` of promise templates. `{daily}` in a template becomes your daily notes folder. Enabling adds the templates as active promises (or resumes them); disabling pauses them. The Chief of Staff bundle:

| Promise | Cadence | Kept when |
|---|---|---|
| `cos-morning-brief` | daily | Today's note has a `### Morning brief` section of 3 or more lines. |
| `cos-follow-ups` | on a commitment made | `Promises/Follow-ups.md` has an open `- [ ]` follow-up. |
| `cos-slipping` | weekly | `Promises/Weekly/<week>.md` has a `## Slipping` section. |

Its skills, `morning-brief` and `audience-draft`, check that the bundle is on before they do anything.
