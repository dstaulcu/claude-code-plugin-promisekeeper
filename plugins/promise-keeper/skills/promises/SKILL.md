---
name: promises
description: Shows how the user's promises are going (kept, due, missed, health over 7 and 30 days, with evidence links), and sets them up, adds, pauses, resumes, renegotiates or archives one, or turns the Chief of Staff bundle on or off.
argument-hint: "[report | init | add <what> | pause <id> | resume <id> | renegotiate <id> | archive <id> | bundle chief-of-staff on|off]"
disable-model-invocation: true
---

# /promises

Load this plugin's `promise` skill first and follow it. Run the engine with the command line the SessionStart context gives. The user's arguments: $ARGUMENTS

- **No arguments or `report`.** Run `report`. Answer with the result first: how many are kept, due and missed today, then any miss with its fix and any promise that is at risk or broken. Link the evidence notes. Keep it short; the user can ask for the full report.
- **`init`.** First run `discover -Vault "<vault>"` (read-only). Tell the user in a line or two what it found, and ask only about what it lists as missing; on a vault that is already laid out it usually lists nothing, so ask nothing. If it names settings that differ from the vault, say they can change them in `/plugin` (pick promise-keeper). Then run `init -Vault "<vault>"`. It writes `Promises/promises.json` with one promise (keep the daily note current, in the daily notes folder it found) and starts the ledger. Say what it set up.
- **`add <what>`.** Draft the contract from what they said and from the vault (who it is for, where it goes, when it is due, how we'll know it was kept). Show it in plain words. Add it only on their yes, or as `suggested` if they want to wait.
- **`pause`, `resume`, `archive`.** `set-state` with a reason in their words. `retire` is the old name for archive and still works.
- **`renegotiate <id>`.** Ask what should change, write only those fields to a temp JSON file, and run `renegotiate`. Tell them the old terms are kept in the history.
- **`bundle chief-of-staff on|off`.** `bundle -Name chief-of-staff -Action enable|disable`. On adds its promises (morning brief, follow-ups, what's slipping); off pauses them and keeps their history. Say which promises it added or paused.
