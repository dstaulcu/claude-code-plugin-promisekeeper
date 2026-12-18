# Concepts

Plain words for the ideas behind Promise Keeper. Users: you only need the first three.

## Vault

An Obsidian vault is a folder of Markdown notes. Promise Keeper knows its layout (daily notes, projects, tools, people, tags) and looks there before it answers you or asks you. Your personal vault is the `vault_path` setting. You can list more vaults, such as a team vault, in `promises.json`.

## Promise

Something Claude does for you, again and again, that anyone can check. Each promise says:

- **who keeps it** (the promisor: usually "Claude, for me") and **who it is for** (the promisee: you, a teammate, the team);
- **where it writes** (one or more vaults and a folder) and its **privacy class** (personal, team or public);
- **when it is due**: daily, weekly, on an event (a task closed, a decision made, a new tool used) or on demand;
- **how we'll know it was kept**: a sentence, and a check the engine runs (the note is at this path, contains this heading, has at least this many lines, has this frontmatter);
- **the one step to fix it** when it is missed.

The first promise is "keep today's daily note current". `/promise-keeper:promises add` makes more.

## Ledger

`Promises/Promise Ledger.md` in your vault: one line for every keep, miss, change of state and sign-off, newest at the bottom, never rewritten. A keep line carries the note it wrote, the time, who kept it and a short hash of the note as written. **No evidence, not kept**: a keep line without a hash counts as missed.

## Report and health

The report reads the ledger and says, for each active promise, whether this period's promise is kept, due, missed or not due. It also gives each promise a kept rate over the last 7 and 30 days, its last keep, its open misses, and flags:

- **broken**: missed three periods in a row (time to renegotiate or archive it);
- **at risk**: something it depends on is missed or broken.

## Lifecycle

A promise is **suggested** (drafted, writes nothing), **active**, **paused** or **archived** (final). Kept and missed are what happens to it each period; renegotiated is a change of terms with the old terms kept in its history. Every change records who and when.

## Bundle

A named set of promise templates and skills you opt into. Chief of Staff is the first: a daily morning brief, a follow-ups list and a weekly "what's slipping" note, plus drafting for a named reader. Turning it off pauses its promises and keeps their history.

## In Claude Duet's words

Promise Keeper uses Claude Duet's names where the two mean the same thing, so moving between them needs no translation:

| Claude Duet | Promise Keeper |
|---|---|
| Suggested task (waits for your yes) | **suggested** promise (was `proposed`) |
| Archived (put away, history kept) | **archived** promise (was `retired`) |
| Morning brief | the Chief of Staff **morning brief** (was "day view": `cos-morning-brief`, `/promise-keeper:morning-brief`) |

Groups, channels and a tasks list have no counterpart yet; they are the feature request in issue 2. Older configs and ledgers keep working: `migrate` rewrites the config with the new names, and old names in the ledger are read as the new ones.

## Team vault

A vault with `"scope": "team"`. Only team- or public-class promises can write there; text tagged as personal is refused; shared notes are re-read and appended to, never overwritten; each write says who kept it and waits for the promisor's yes unless the promise says otherwise.
