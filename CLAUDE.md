# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A Claude Code plugin (`promise-keeper`, display name Promise Keeper) that is also its own marketplace (`promise-keeper`, in `.claude-plugin/marketplace.json`). There is no build step. The plugin lives in `plugins/promise-keeper/`: skills (Markdown rules), a promise engine (`scripts/promise-lib.ps1` + `scripts/promises.ps1`, with the read-only vault reader `scripts/vault-schema.ps1` for `discover` and `tags`, `scripts/board-lib.ps1` for groups, channels, tasks and the board pages, and `scripts/web-lib.ps1` + `web/board.html` for the opt-in browser page, `serve`), two hooks and the opt-in Chief of Staff bundle (`bundles/chief-of-staff/`). User docs: `README.md` (users, then administrators, then developers) and `docs/`. Requirements and their traceability: `docs/requirements.md`.

## Commands

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Promises.ps1   # engine self-test (throwaway vaults in %TEMP%)
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Hooks.ps1      # hook self-test
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\validate.ps1      # claude plugin validate . --strict; scripts\validate.sh is the bash twin
```

Each test script runs whole (no per-test selection) and prints PASS/FAIL per check. `PROMISE_KEEPER_NOW` fixes the engine's clock and `PROMISE_KEEPER_USER` its user name. CI runs both on windows-latest.

## Architecture

- **Skills are the rules.** `skills/vault/` (+ `references/`) holds every rule about how the vault is organized and written; `skills/promise/` holds the promise contract. `skills/promises/` is the `/promises` command; `skills/tasks/` and `skills/channels/` are the Duet-style tasks list, channels and groups; `morning-brief` and `audience-draft` belong to the bundle and check that it is on.
- **The engine keeps the books.** `promises.json` (in `<vault>/Promises/` unless `promises_file` says otherwise) holds vaults, bundles, promises, groups, channels (`main` always first) and tasks (working, ready, stopped, resolved); `Promises/Promise Ledger.md` is append-only, one line per keep, miss or change. A keep reads the note back, runs `kept.check` and records a 12-hex SHA-256; a kept line without a sha counts as missed. Status, health (7/30 days), broken (3 misses in a row) and at-risk (an upstream miss) are all derived from the ledger.
- **Hooks are the plumbing.** `session-start.ps1` gives the vault layout, the engine command line, promises due and open misses (to raise in the first reply) and the bundle state. `stop-nudge.ps1` scores the transcript (edit outside the vault 1, commit 3, a daily-note write resets) and blocks once at >= 3, at most every 90 minutes, never when `stop_hook_active`, asking for the log and the daily-notes keep. `common.ps1` is dot-sourced by both.
- **Settings** reach scripts as `CLAUDE_PLUGIN_OPTION_<KEY>`. The first six keep obsidian-vault's names.

## Invariants (do not weaken)

1. Writes stay inside configured vaults and never touch hidden folders (`Resolve-PkVaultPath`).
2. A personal-class promise never routes to a team or public vault; text with a `personalTags` tag never goes to a non-personal vault.
3. Shared notes are re-read and appended to, never overwritten; each shared write carries attribution and, by default, the promisor's sign-off.
4. The ledger is append-only. `promises.json` is written only through `Save-PkConfig` (atomic). A promise's `id` and history never change (the one exception: `cos-day-view` became `cos-morning-brief` in schema 2, mapped by `$script:PkIdAliases` when reading the config and the ledger); archived is final.
5. No evidence, not kept. A failed write is recorded as missed, never silent.
6. The Chief of Staff bundle is off by default; disabling pauses its promises and keeps their history.
7. Board pages are written only by `Write-PkBoardPage`, and only over a page whose frontmatter carries `generated-by: promise-keeper`; a page the user made is skipped. The Main channel always exists and can't be archived; task and channel changes each write a ledger line.

## Conventions that matter

- Scripts stay **Windows PowerShell 5.1 compatible, ASCII-only, CRLF**; no PS7 syntax, no Node.js, no network calls (the one listener is `serve` in `scripts/web-lib.ps1`: loopback only, Host and Origin checked, a per-run key on every API call; keep it that way). Every hook error path must `exit 0`. Engine exit codes: 0 ok, 1 usage, 2 refused, 3 missed.
- Nothing personal in the repo; examples use `C:\Users\you\...`.
- Bump `version` in `plugin.json` for an update to reach users, with a `CHANGELOG.md` entry that opens with a plain-language line (and a `docs/upgrading.md` row if users must act).
- A change to behavior or a setting updates the docs in the same change: README command table, `docs/settings.md`, `docs/promises.md`, `docs/how-it-works.md`, and `tests/`.
