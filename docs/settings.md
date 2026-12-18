# Settings

Two places hold settings: the plugin's own settings (asked at install, changed in `/plugin`), and `promises.json` in your vault.

## Plugin settings

| Setting | Default | What it does |
|---|---|---|
| `vault_path` | empty | Your personal vault's root folder (the one with `.obsidian`). Empty turns the hooks off. |
| `daily_notes_folder` | `Daily Notes` | Folder of `YYYY-MM-DD.md` daily notes, relative to the vault or a full path inside it. If that folder is not in the vault, the folder in Obsidian's own Daily notes settings is used. |
| `proposed_tags_folder` | `Tags/_local` | Where a session writes a proposed tag page (`<folder>/<facet>/<name>.md`, `status: proposed`). Its top folder (`Tags`) is also where the tag list is read from, at every level. |
| `tools_folder` | `30-Resources/Tools` | Where each git repo gets a page (`<folder>/<repo>/readme.md`) and `Code Projects Index.md`. |
| `end_of_session_nudge` | on | After a session edits files or commits, Claude is asked once to log the work and record the daily-notes keep. |
| `repo_tool_pages` | on | Each session is told whether its repo has a Tools page, and asked once to create or refresh it. |
| `promises_file` | empty | Full path to `promises.json`. Empty means `Promises/promises.json` in the vault. |
| `member_name` | Windows user name | The name written with each keep, each change and each team-vault write. |

The first six have the same names and meanings as in the obsidian-vault plugin.

## promises.json

Created by `/promise-keeper:promises init`. Top-level fields:

| Field | What it holds |
|---|---|
| `schemaVersion` | The file's schema version (3). `migrate` rewrites an older file at this version. |
| `ledger` | Path of the ledger in the personal vault. Default `Promises/Promise Ledger.md`. |
| `personalTags` | Tags that mark text as personal; it is never sent to a team or public vault. Default: `area/health`, `area/family`, `area/home`, `area/finance`, `private`, `personal`. |
| `vaults` | `[{ "name", "path", "scope" }]`, scope `personal`, `team` or `public`. The vault named `personal` (else the first one listed) holds the ledger. |
| `bundles` | `{ "chief-of-staff": { "enabled": false } }`. Change it with the `bundle` command, not by hand. |
| `promises` | The promises. Fields: [Promises](promises.md#the-contract). |
| `groups` | `[{ "id", "title", "createdAt" }]`. Change them with `group-add` and `group-set`. |
| `channels` | `[{ "id", "title", "group", "topic", "state", "createdAt" }]`, state `active` or `archived`. `main` is always first. |
| `tasks` | `[{ "id", "title", "channel", "state", "promise", "due", "note", "waitingOn", "history", ... }]`, state `working`, `ready`, `stopped` or `resolved`. Change them with `task-add` and `task-set`. |
| `board` | `{ "folder": "Promises/Board", "enabled": false }`. `folder` is relative to the personal vault; `enabled` is set by the `board` command. |

An example with a team vault: `plugins/promise-keeper/config/promises.example.json`.

Change promises through `/promise-keeper:promises` (or the engine), which validates them, keeps their history and writes the file atomically. If you edit the file by hand, run the engine's `report` afterwards: it refuses a file it can't read and says why.
