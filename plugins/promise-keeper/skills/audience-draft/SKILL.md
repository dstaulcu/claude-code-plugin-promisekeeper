---
name: audience-draft
description: Part of the opt-in Chief of Staff bundle. Drafts a message, update or summary for a named audience (a person, a team, leadership, family) from the user's own words, enriched with what the vault knows about that audience and the subject. Use only when the Chief of Staff bundle is on and the user asks for a draft for someone.
argument-hint: "<audience> <what to say>"
disable-model-invocation: true
---

# Draft for an audience (Chief of Staff)

First check the bundle is on: the SessionStart context says "Chief of Staff bundle: on", or run `bundle -Name chief-of-staff -Action status`. If it is off, say so in one line and offer `/promise-keeper:promises bundle chief-of-staff on`; do not draft.

The user's request: $ARGUMENTS

1. **Find the audience in the vault.** Look for their person page, team page or project hub, and recent daily notes that mention them. Note what they care about, what they already know, and anything owed to them. Say which facts came from the vault.
2. **Keep the user's words.** Their message is the spine. Enrich it with facts from the vault (dates, names, status, links); never replace what they said, change their position, or add promises they didn't make.
3. **Fit the audience.** Lead with what the reader needs, at the depth they need it. Leadership gets the outcome and the ask; a teammate gets the detail. Write in the user's voice, first person, no AI sign-off.
4. **Keep private things private.** Leave out anything tagged personal (health, family, home, money) unless the audience is the user themself or they asked for it.
5. **Show the draft.** Never send it. If it commits the user to something new, say so beside the draft so they can decide.
6. If the draft creates something the user now owes someone and `cos-follow-ups` is active, run `due -Id cos-follow-ups`, append the follow-up with `append`, and record the keep.
