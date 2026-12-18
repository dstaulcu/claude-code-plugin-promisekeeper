# How it works

Sequence diagrams for administrators and developers. The keep itself is in the [README](../README.md#how-a-promise-is-kept).

## Session start

```mermaid
sequenceDiagram
    participant CC as Claude Code
    participant H as SessionStart hook
    participant E as Promise engine
    participant V as Vault
    CC->>H: session starts (startup, resume, clear, compact)
    H->>V: is vault_path set and present?
    alt no vault
        H-->>CC: one line: how to set vault_path (or nothing)
    else vault found
        H->>E: report -Format brief
        E->>V: read promises.json and the ledger
        E-->>H: due today, open misses and fixes, at risk, broken
        H-->>CC: vault layout, today's note, engine command line, promises due and missed, tasks ready for you, bundle on or off
        Note over CC: the first reply raises any miss, with its one-step fix
    end
```

## A team write with sign-off

```mermaid
sequenceDiagram
    participant U as You
    participant C as Claude
    participant E as Promise engine
    participant T as Team vault
    participant P as Personal vault (ledger)
    C->>U: "I'd add this to Team Decisions. OK?"
    U->>C: yes
    C->>E: append -Id team-decisions -Note Decisions.md -TextFile t.md -SignedOffBy Pat
    E->>E: routing (class vs vault scope), personal-tag check
    alt refused
        E-->>C: Refused: reason (exit 2), nothing written
    else allowed
        E->>T: re-read the note, append the text with attribution
        E->>T: read it back, run the definition of kept
        E->>P: ledger: kept, sha, by, signoff
        E-->>C: Kept (exit 0)
    end
```

Without `-SignedOffBy`, a promise that needs sign-off is refused, so Claude always asks first.

## A forced miss

```mermaid
sequenceDiagram
    participant C as Claude
    participant E as Promise engine
    participant V as Vault
    C->>E: append (the target folder can't be written)
    E->>V: write fails
    E->>V: ledger: missed, reason "write failed: ..."
    E-->>C: Missed (exit 3)
    Note over C,V: next session: the miss is in the first reply and the report
```

## Turning the Chief of Staff bundle on and off

```mermaid
sequenceDiagram
    participant U as You
    participant C as Claude
    participant E as Promise engine
    U->>C: /promise-keeper:promises bundle chief-of-staff on
    C->>E: bundle -Name chief-of-staff -Action enable
    E->>E: add cos-morning-brief, cos-follow-ups, cos-slipping (or resume them)
    E-->>C: Bundle on. Added: ...
    U->>C: ... later: bundle chief-of-staff off
    C->>E: bundle -Action disable
    E->>E: pause the bundle's promises, keep their history
```

With the bundle off, `morning-brief` and `audience-draft` stop at their first step and the session context says the bundle is off.

## A task that keeps a promise

```mermaid
sequenceDiagram
    participant U as You
    participant C as Claude
    participant E as Promise engine
    participant V as Vault
    U->>C: /promise-keeper:tasks add fix the gate sensor, in House
    C->>E: task-add -Title ... -Channel house -Promise log-closed-tasks
    E->>V: ledger: task-added task-1
    E->>V: rebuild the board pages (if on)
    U->>C: the installer has to come back
    C->>E: task-set -Id 1 -State stopped -WaitingOn "the installer"
    U->>C: it's fixed
    C->>E: task-set -Id 1 -State resolved
    E->>V: ledger: task-resolved task-1, then due log-closed-tasks
    E-->>C: task-1 is resolved. Due: log-closed-tasks
    C->>V: log the closed task in today's note, then record the keep
```

Tasks never leave the vault: they live in `promises.json`, every change is a ledger line, and the board pages (Home, Tasks, one per channel) are rebuilt from them. A board page you made yourself, with no `generated-by: promise-keeper` in its frontmatter, is left alone.

## The browser page

```mermaid
sequenceDiagram
    participant U as You
    participant B as Browser page
    participant E as Promise engine (serve)
    participant C as Claude Code
    U->>C: /promise-keeper:tasks page
    C->>E: serve (runs in the background)
    E-->>U: http://127.0.0.1:8765/?key=...
    U->>B: add "Fix the gate", for Claude
    B->>E: task-add (with the key)
    E->>E: same checks, promises.json, ledger line
    Note over C: next session start
    C->>E: read tasks
    E-->>C: Working, for Claude: task-1 Fix the gate
    C->>E: task-set -Id 1 -State ready
    B->>E: refresh every few seconds
    E-->>B: task-1 is ready for you
```

The page is a view on the same `promises.json`: every change goes through the engine functions the commands use, writes a ledger line and rebuilds the board pages if they are on. It listens on 127.0.0.1 only, answers only to the host names `127.0.0.1` and `localhost` on its port, and each API call must carry the key printed when it started (a new one each run). It stops when you press Stop on the page or Ctrl+C in its window.

## The end-of-session nudge

```mermaid
sequenceDiagram
    participant CC as Claude Code
    participant S as Stop hook
    CC->>S: Claude finishes a turn
    S->>S: read new transcript lines, score edits (1) and commits (3); a daily-note write resets to 0
    alt score >= 3, no nudge in 90 minutes, not already in a Stop loop
        S-->>CC: block once: log the work in today's note, then keep -Id daily-notes
    else
        S-->>CC: nothing
    end
```

Every error path in both hooks exits 0, so a hook can never trap a session.
