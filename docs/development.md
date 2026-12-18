# Development

For people changing the plugin. Users: start at the [README](../README.md).

## Layout

See the [README's developer section](../README.md#layout). In short:

- **Skills are the rules.** `skills/vault/` (and its `references/`) holds every rule about how the vault is organized and written; `skills/promise/` holds the contract and how to keep a promise. Changing behavior usually means editing Markdown, not a script.
- **The vault reader never writes.** `scripts/vault-schema.ps1` (dot-sourced by the library) reads the vault's layout (`Find-PkVaultSchema`) and its tags (`Get-PkTagIndex`). It skips hidden folders and links and caps how many notes it reads; hooks call it only with `-NoScan` so a session start stays fast.
- **The engine is the bookkeeping.** `scripts/promise-lib.ps1` (functions, no side effects when dot-sourced) and `scripts/promises.ps1` (the command line). Writes to `promises.json` go through `Save-PkConfig` (atomic); the ledger is only ever appended to.
- **Hooks are the plumbing.** `hooks/scripts/session-start.ps1` and `stop-nudge.ps1`, with shared helpers in `common.ps1`.
- **There is no build step.** The plugin is the folder; the repo is its own marketplace.

## Rules for scripts

- Windows PowerShell 5.1 only: no PowerShell 7 syntax (`??`, `?.`, ternaries, `-Parallel`), no Node.js, no network.
- ASCII-only, CRLF line endings (`.gitattributes`). 5.1 reads BOM-less files in the ANSI code page.
- Every hook error path exits 0. The engine's exit codes are 0, 1 (usage), 2 (refused), 3 (missed).
- Never write outside a configured vault, never into a hidden folder (`Resolve-PkVaultPath`).
- Nothing personal in the repo: example paths are `C:\Users\you\...`.

## Try your change

```powershell
claude plugin marketplace add <path to your clone>
claude plugin install promise-keeper@promise-keeper --scope user
```

Then start a new session. `PROMISE_KEEPER_NOW` (an ISO time with offset) fixes the engine's clock, and `PROMISE_KEEPER_USER` its user name, for experiments and tests.

## Check your change

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Promises.ps1   # engine: contract, ledger, routing, health
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Hooks.ps1      # hooks, in a throwaway vault
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\validate.ps1      # claude plugin validate . --strict
```

Each test script builds throwaway vaults under `%TEMP%`, prints PASS or FAIL per check, and exits 1 on any failure. CI (`.github/workflows/test.yml`) runs both on `windows-latest` with Windows PowerShell 5.1, plus an ASCII check.

## Release

1. Bump `version` in `plugins/promise-keeper/.claude-plugin/plugin.json`.
2. Add a `CHANGELOG.md` section that opens with one plain-language line, and a `docs/upgrading.md` row if users must act.
3. Check the README layers and `docs/how-it-works.md` still match, and update `docs/requirements.md` if a requirement moved.
4. Merge, then tag `vX.Y.Z`.
