# Promise Keeper

Your AI assistant makes small promises about your notes, and keeps them. When it misses one, it tells you, with a one-step fix.

*A prototype that shows promise.*

*This page reads in three layers. **Users** start here and can stop after "Get started". **Administrators** continue at [For administrators](#for-administrators). **Developers** continue at [For developers](#for-developers).*

---

# For users

[Obsidian](https://obsidian.md) keeps your notes as plain files in one folder, called a **vault**. [Claude Code](https://claude.com/claude-code) is an AI assistant you work with in a terminal. Promise Keeper is a **plugin** (an add-on) for Claude Code that keeps your vault up to date and proves it.

## What it does

- **Your day writes itself down.** As work gets done, Claude adds a short line to today's note: what got done or decided, tagged so you can find it later.
- **It looks in your vault first.** Asked about a project, a person or a tool, Claude checks your notes before it answers or asks you.
- **Every promise is a small contract.** "Keep today's daily note current" says who keeps it, who it is for, when it is due, and how anyone can tell it was kept.
- **Every keep leaves proof.** A line in a promise ledger in your vault, with the note, the time and a short fingerprint of what was written. No proof, not kept.
- **A missed promise is never silent.** The next session raises it in its first reply, with one step to fix it. Three misses in a row and it suggests changing or retiring the promise.
- **Tasks, channels and groups, like Claude Duet.** Keep a list of tasks (working, ready for you, stopped, resolved), file tasks and promises in channels, and file channels in groups. Optional pages in your vault (Home, Tasks and one per channel) show it all at a glance.
- **Chief of Staff, if you want it.** An opt-in bundle that lays out your day and drafts updates for a named reader. Off until you turn it on.

Nothing it writes leaves your computer, and nothing private is ever routed to a team vault.

## Get started

You need Claude Code on **Windows** (Windows PowerShell 5.1, which every Windows PC has; no Node.js) and read access to this repository: it is private, so sign in to GitHub as someone the owner has added (`gh auth login`, then `gh auth setup-git`). About five minutes.

1. **Install the plugin.** In a terminal:

   ```powershell
   claude plugin marketplace add dstaulcu/claude-code-plugin-promisekeeper
   claude plugin install promise-keeper@promise-keeper --scope user
   ```

2. **Point it at your notes.** When Claude Code asks, give your vault folder (the one that contains a `.obsidian` folder).

3. **Make your first promise.** Start a session and type `/promise-keeper:promises init`. Claude first reads how your vault is already laid out (daily notes, templates, tags, repo pages) and asks only about what it can't find; on a vault you already use, that is usually nothing. Then it writes `Promises/promises.json` with one promise, "keep today's daily note current", and starts the ledger.

4. **Check it.** Do some work, then type `/promise-keeper:promises`. You get today's report: kept, due or missed, with a link to the note that proves it.

### The 60-second demo

```text
You:    /promise-keeper:promises add  every new tool I try gets a page in Tools with a two-line description
Claude: Here is the promise: kept by Claude for you, personal, kept each time you use a new tool,
        kept when Tools/<name>.md has "type: tool" and at least 2 lines. Add it?
You:    yes
        ... you install and try a new tool ...
Claude: Wrote Tools/ripgrep.md and recorded the keep (sha 3f9a1c0b7e22).
You:    /promise-keeper:promises
Claude: 2 promises. daily-notes kept today ([[2026-12-17]]); new-tools kept ([[Tools/ripgrep]]).
        Kept rate this week: 100%.
```

And the next morning, if yesterday's note was never written:

```text
Claude: Missed promise: daily-notes for 2026-12-16 (Keep today's daily note current.)
        One step to fix: add a Completed bullet for the work to that day's note, then record the keep.
```

### Commands

| Command | What it does |
|---|---|
| `/promise-keeper:promises` | Today's promise report: kept, due, missed, at risk, with evidence links and 7- and 30-day kept rates. |
| `/promise-keeper:promises init` | Reads your vault's layout, asks only about gaps, then sets up the promises file and the ledger with one promise (the daily note). |
| `/promise-keeper:promises add <what>` | Turns what you say into a promise contract, shows it, and adds it on your yes. |
| `/promise-keeper:promises pause \| resume \| archive <id>` | Changes a promise's state. Archived is final; history stays. |
| `/promise-keeper:promises renegotiate <id>` | Changes a promise's terms. The old terms stay in its history. |
| `/promise-keeper:promises bundle chief-of-staff on \| off` | Turns the Chief of Staff bundle on or off. |
| `/promise-keeper:tasks` | Your tasks, ready for you first. Also adds, changes, moves and resolves them (`/promise-keeper:tasks add <what>`). |
| `/promise-keeper:channels` | Your channels and groups. Also adds, archives and files them, and turns the board pages on (`/promise-keeper:channels board on`). |
| `/promise-keeper:tasks page` | Opens your channels and tasks as a page in your browser, where you can add, move and resolve tasks. Tasks you add there for Claude are named at the next session start. |
| `/promise-keeper:log-session [what to log]` | Logs this session in today's daily note now. |
| `/promise-keeper:morning-brief` | Chief of Staff: lays out today in your daily note (bundle on only). |
| `/promise-keeper:audience-draft <reader> <what>` | Chief of Staff: drafts an update shaped for one reader. You send it (bundle on only). |

You can also just say it: "promise me you'll keep the team tool catalog up to date", "how are my promises going?", "make that a thing".

### Coming from the obsidian-vault plugin?

Promise Keeper carries over its vault rules, daily notes, to-dos, tags and repo pages, and keeps your settings' names. Chores, digests, grooming, archive and vault setup are not in this first version. See [Moving from obsidian-vault](docs/migration.md).

---

# For administrators

## Install, update, remove

```powershell
claude plugin marketplace add dstaulcu/claude-code-plugin-promisekeeper
claude plugin install promise-keeper@promise-keeper --scope user
claude plugin marketplace update promise-keeper     # then restart Claude Code to update
claude plugin uninstall promise-keeper@promise-keeper
```

Settings are asked for at install and can be changed in `/plugin`. The ones that matter most:

| Setting | Default | What it does |
|---|---|---|
| `vault_path` | empty | The personal vault. Empty turns the hooks off. |
| `daily_notes_folder` | `Daily Notes` | Where `YYYY-MM-DD.md` daily notes live. |
| `promises_file` | empty | Full path to `promises.json`. Empty means `Promises/promises.json` in the vault. |
| `member_name` | Windows user name | The name written with each keep and each team-vault write. |
| `end_of_session_nudge` | on | Asks Claude once to log a session's work. |

Every setting: [docs/settings.md](docs/settings.md).

## What it reads, writes and sends

| | |
|---|---|
| **Reads** | The vault folders, `promises.json`, the ledger, the session transcript (Stop hook, to count edits and commits). |
| **Writes** | Lines in daily notes and notes a promise names; `promises.json` (only through the engine, atomically); the ledger (append only). Nothing outside the vaults named in `promises.json`, nothing in hidden folders. |
| **Sends** | Nothing. No network calls, no telemetry. The browser page (`serve`) listens on this computer only (127.0.0.1), needs a new key each run, and stops when you press Stop. |
| **Off by default** | The Chief of Staff bundle. Promises you draft but don't confirm stay `suggested` and write nothing. |

## Team vaults

List a shared vault in `promises.json` with `"scope": "team"`. A promise routes there only if its class is `team` or `public`; a `personal` promise is refused. Text with a personal tag (health, family, home, finance by default) is refused for any non-personal vault. Every team write is appended after a fresh read, carries who kept it and when, and waits for the promisor's sign-off unless the promise says otherwise. See [docs/promises.md](docs/promises.md).

## Troubleshooting

| You see | Likely cause |
|---|---|
| Nothing about the vault at session start | `vault_path` empty or wrong; check `/plugin`. |
| "Promises: not set up yet" | Run `/promise-keeper:promises init`. |
| A promise shows missed though the note exists | The keep was never recorded, or the note fails the promise's definition of kept. The report says which. |
| "Refused: ..." | Routing, privacy or sign-off rule. The message names the rule. |

More: [docs/troubleshooting.md](docs/troubleshooting.md).

---

# For developers

## How a promise is kept

```mermaid
sequenceDiagram
    participant U as You
    participant H as SessionStart hook
    participant C as Claude
    participant E as Promise engine (promises.ps1)
    participant V as Vault

    H->>E: report (brief)
    E->>V: read promises.json and the ledger
    E-->>H: due today, open misses with their fix
    H-->>C: session context
    C-->>U: first reply raises any miss
    U->>C: work
    C->>V: write the note the promise covers
    C->>E: keep -Id daily-notes -Note Daily Notes/2026-12-17.md
    E->>V: read the note back, run the definition of kept
    alt check passes
        E->>V: ledger: kept, sha, by, time
    else check fails or note missing
        E->>V: ledger: missed, reason
    end
    E-->>C: Kept / Missed (exit 0 / 3)
```

More diagrams (team write with sign-off, bundle on and off, the Stop-hook nudge): [docs/how-it-works.md](docs/how-it-works.md).

## Layout

```
.claude-plugin/marketplace.json            this repo is its own marketplace: promise-keeper
plugins/promise-keeper/
  .claude-plugin/plugin.json               manifest and settings
  skills/vault/                            the vault rules (layout, daily notes, notes, tags, to-dos, repo pages)
  skills/promise/                          the promise contract and how to keep one
  skills/promises/                         /promises: report, init, add, pause, renegotiate, bundle
  skills/log-session/                      /log-session
  skills/morning-brief/, skills/audience-draft/ the Chief of Staff bundle's skills
  scripts/promise-lib.ps1, promises.ps1    the promise engine and its command line
  scripts/vault-schema.ps1                 reads the vault's layout and its tags (read-only)
  bundles/chief-of-staff/bundle.json       the bundle's promise templates
  config/promises.example.json             an example promises file
  hooks/                                   SessionStart and Stop hooks (Windows PowerShell 5.1)
tests/Test-Promises.ps1, Test-Hooks.ps1    self-tests in throwaway vaults
docs/                                      concepts, promises, settings, how it works, migration, requirements
```

**Skills are the rules, scripts are the bookkeeping.** Everything is Windows PowerShell 5.1, ASCII-only, no Node, no network (the optional browser page listens on 127.0.0.1 only). Every hook error path exits 0, so a bug can never trap a session.

## Test

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Promises.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Hooks.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\validate.ps1
```

CI runs the two test scripts on `windows-latest`. Details: [docs/development.md](docs/development.md). Requirements and how each is met: [docs/requirements.md](docs/requirements.md).

## Documentation

| Page | For |
|---|---|
| [Concepts](docs/concepts.md) | Vaults, promises, the ledger, bundles, in plain words |
| [Promises](docs/promises.md) | The contract, states, evidence, health, routing, sign-off |
| [Settings](docs/settings.md) | Every plugin setting and every `promises.json` field |
| [How it works](docs/how-it-works.md) | Sequence diagrams |
| [Moving from obsidian-vault](docs/migration.md) | What carries over, what doesn't yet |
| [Troubleshooting](docs/troubleshooting.md) | When something doesn't happen |
| [Development](docs/development.md) | Changing and testing the plugin |
| [Requirements](docs/requirements.md) | The requirements and where each is met |
| [Changelog](CHANGELOG.md) | What changed in each version |

## License

MIT. See [LICENSE](LICENSE).
