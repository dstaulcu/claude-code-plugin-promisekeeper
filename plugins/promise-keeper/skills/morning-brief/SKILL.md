---
name: morning-brief
description: Part of the opt-in Chief of Staff bundle. Lays out the user's day in today's daily note: what is due, open promise misses, the to-dos that matter most and the follow-ups waiting on them, and keeps the cos-morning-brief promise. Use only when the Chief of Staff bundle is on and the user asks for their day, or the cos-morning-brief promise is due.
argument-hint: "[anything to weigh today]"
disable-model-invocation: true
---

# Morning brief (Chief of Staff)

First check the bundle is on: the SessionStart context says "Chief of Staff bundle: on", or run `bundle -Name chief-of-staff -Action status`. If it is off, say so in one line and offer to turn it on; write nothing.

The user's notes for today: $ARGUMENTS

1. Run `report` and read today's daily note, the Task Board's To Do and Doing, `Promises/Follow-ups.md` and any calendar or project notes the vault has for today.
2. Pick at most three things that matter most today, each with why in a clause. Put open misses with their fix first, because a miss is a broken promise.
3. Write a `### Morning brief` section into today's daily note (create the note from the vault's template if it is missing), as short lines: the three things, what is due, follow-ups waiting on the user, anything at risk. Follow the `vault` skill's formats and tags.
4. Record the keep: `keep -Id cos-morning-brief -Note <daily notes folder>/<yyyy-MM-dd>.md`.
5. Reply with the three things in a line each. The note has the rest.
