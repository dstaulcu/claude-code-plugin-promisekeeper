---
name: promise
description: The promise contract and how to keep one. A promise is something Claude does for the user on a schedule or a trigger, such as keeping today's daily note current, with a promisor, a promisee, a testable definition of kept and a ledger entry with evidence each time it is kept or missed. Use before keeping, adding, pausing, renegotiating or retiring a promise, when the SessionStart hook reports a promise due or missed, when a task closes or a decision is made that a promise covers, or when the user says "promise", "you promised", "keep track of" or "make that a thing".
when_to_use: The SessionStart hook lists promises due or missed; the user asks you to promise, keep or stop keeping something; a write in the vault is what a promise covers; the user asks how a promise is going.
argument-hint: "[what to promise, or the promise id]"
---

# Keeping promises

A promise is a small, testable contract. Promise Keeper's job is to keep it, prove it with evidence, and say so plainly when it doesn't. The engine is `scripts/promises.ps1` in this plugin. The SessionStart context gives the exact command line to run it (`... -Config "<path>" <command>`); use that line, from Bash or PowerShell.

## The contract

Every promise in `promises.json` has:

| Field | Meaning |
|---|---|
| `id` | Kebab-case name, stable for the promise's life. |
| `description` | What is promised, in one sentence the user would recognise. |
| `promisor` / `promisee` | Who keeps it and who it is for (`self` when it is for the user). |
| `class` | `personal`, `team` or `public`: the most open place the content may go. |
| `vaults` | Which vaults it writes to (names from the config's `vaults` list). |
| `cadence`, `events` | `daily`, `weekly`, `event` (due when an event is recorded) or `on-demand`. |
| `kept` | The definition of kept: a sentence plus a `check` (path pattern with `{date}`, `{week}`, `{yyyy}`, `{MM}`; `contains`; `minLines`; `frontmatter`). |
| `fix` | The one step that keeps it when it was missed. |
| `dependsOn` | Promises it relies on; a miss upstream marks it at risk. |
| `requiresSignoff` | When true (default for a shared vault or another promisee), each write needs the user's yes. |
| `state` | `suggested`, `active`, `paused` or `archived` (older configs said `proposed` and `retired`; both still work). Kept and missed are outcomes in the ledger, not states. |
| `history` | Every change of state or terms, with the old terms kept. |

The ledger, `Promises/Promise Ledger.md`, is append-only. One line per event: time, event, id, vault, note link, a 12-character hash of what was written, and who. A kept line without a hash does not count.

## Keeping one

1. Do the write the promise describes, following the `vault` skill's formats.
2. Record it: `keep -Id <id> -Note <vault-relative path>`. The engine reads the note back, applies the definition of kept and writes `kept` with the hash, or `missed` with the reason. Never write ledger lines by hand.
3. For a note other people also write to (a team vault, a shared log), use `append -Id <id> -Note <path> -TextFile <file>` instead of editing it yourself: it re-reads the note, appends without overwriting, adds attribution, reads it back and records the keep in one step.
4. If the engine answers **Refused** (exit 2), nothing was written. Tell the user why in one line. For sign-off, ask them; on their yes, run it again with `-SignedOffBy <their name>`.
5. If it answers **Missed** (exit 3), say so in your reply. A miss is never silent.

When a task closes or a decision is made and an `event` promise covers it, run `due -Id <id>` first, then keep it in the same session.

## Missed promises

The SessionStart hook lists each open miss with its one-step fix. In your first reply, before anything else, tell the user in a line or two what was missed and offer the fix. Three misses in a row means the promise no longer fits: suggest renegotiating or archiving it rather than nagging.

## Making and changing promises

- **New promise.** Draft the entry, show it to the user in plain words (what, for whom, when, how we'll know it was kept), and add it with `add -File <entry.json>` only on their yes. If they want to think about it, add it with `"state": "suggested"`; nothing is written for a suggested promise.
- **Pause or resume.** `set-state -Id <id> -State paused|active -Reason "<why>"`.
- **Renegotiate.** `renegotiate -Id <id> -File <changes.json> -Reason "<why>"` with only the changed fields. The old terms stay in the promise's history; never edit `promises.json` by hand to change terms.
- **Archive.** `set-state -Id <id> -State archived`. An archived promise keeps its history and can't come back; add a new one instead.

## Privacy and routing

The engine refuses a write that would put content somewhere more open than the promise's class: personal never goes to a team or public vault. It also refuses text for a shared vault that carries a personal tag (`area/health`, `area/family`, `area/home`, `area/finance`, `private`, `personal`, or the config's `personalTags`). Do not look for a way around a refusal: tell the user.

## Reporting

`report` gives the day's view (missed, due, kept, with evidence links and 7- and 30-day health). `report -Format brief` is what the hook shows. `report -Format json` is for other tools. Use `/promise-keeper:promises` when the user asks how their promises are going.
