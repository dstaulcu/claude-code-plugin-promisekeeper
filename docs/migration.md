# Moving from obsidian-vault

Promise Keeper replaces the obsidian-vault plugin and the Chief of Staff rules in your `CLAUDE.md`. Run one or the other, not both, or every session gets two sets of vault instructions and two end-of-session nudges.

## What carries over

| obsidian-vault | Promise Keeper |
|---|---|
| `vault-upkeep` skill and its references | `vault` skill, same rules (look in the vault first, daily notes as you go, to-dos, tags, repo pages, addendum/revision names) |
| `/obsidian-vault:log-session` | `/promise-keeper:log-session` |
| SessionStart and Stop hooks | Same behavior, plus promises due and missed at session start, and the nudge asks for the daily-notes keep |
| Settings `vault_path`, `daily_notes_folder`, `proposed_tags_folder`, `tools_folder`, `end_of_session_nudge`, `repo_tool_pages` | Same names and meanings; enter the same values |
| Chief of Staff rules in `CLAUDE.md` | The opt-in Chief of Staff bundle |

## Not in this version yet

Chores and `/morning`, digests, tag grooming, backlog grooming, archive, vault setup, colleagues and doctor. They were Node.js scripts; Promise Keeper is PowerShell only, so each will come back as a PowerShell command or a promise. Until then you can keep using obsidian-vault's versions of those commands by hand, with its hooks off (`vault_path` empty in obsidian-vault's settings).

## Steps

1. Note your obsidian-vault settings (`/plugin`, then obsidian-vault).
2. `claude plugin uninstall obsidian-vault@obsidian-vault-tools`.
3. Install Promise Keeper (see the [README](../README.md#get-started)) and enter the same values.
4. Start a session and run `/promise-keeper:promises init`. Your daily notes are untouched; the first promise starts counting from today.
5. If your `CLAUDE.md` holds the Chief of Staff rules, remove them and run `/promise-keeper:promises bundle chief-of-staff on` instead.
