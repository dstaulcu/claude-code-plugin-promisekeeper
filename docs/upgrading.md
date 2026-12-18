# Upgrading

Update with `claude plugin marketplace update promise-keeper`, then restart Claude Code.

When a version needs you to do something, it gets a row here.

| Version | What to do |
|---|---|
| Next | Nothing to do. Your config is read as schema 3: it gains the Main channel, and each promise is filed there. Run `/promise-keeper:promises migrate` to write that to the file. The browser page is new and opt-in: nothing runs until you open it. |
| 0.1.0 | Nothing for new installs. Coming from obsidian-vault: see [Moving from obsidian-vault](migration.md). |

`promises.json` carries a `schemaVersion`. When a later version changes the schema, the engine's `migrate` command upgrades the file in place and keeps every promise's history; that version's row here will say so.
