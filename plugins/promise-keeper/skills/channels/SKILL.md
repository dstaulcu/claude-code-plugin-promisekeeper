---
name: channels
description: Groups and channels, the way Claude Duet organizes work. A channel is a lasting subject (a project, a team, home) with its own promises and tasks; a group files related channels together; Main holds everything not filed elsewhere. Also turns on the board pages in the vault (Home, Tasks, one page per channel). Use to list, add, rename, regroup or archive a channel or group, to file a promise or task in a channel, or to show the board.
when_to_use: The user asks to organize promises or tasks by subject, to make or change a channel or group, where something is filed, or for a view of everything; or says "channel", "group", "board" or "home page".
argument-hint: "[list | add <channel> [in <group>] | group <name> | move <id> <channel> | archive <channel> | board on|off]"
---

# Groups and channels

Run the engine with the command line the SessionStart context gives (`... -Config "<path>" <command>`). The user's arguments: $ARGUMENTS

- **Main** always exists and can't be archived. Promises and tasks that aren't filed elsewhere live there.
- A **channel** has an id (kebab-case, made from its title if not given), a title, a one-line topic and at most one group.
- A **group** is only a heading that files channels together. A channel need not be in one.

## Commands

- **List.** `channels` shows each channel with its group and counts (promises, misses, open tasks, ready for you). `groups` shows each group and its channels. Answer in a few lines, Main first.
- **Add a channel.** `channel-add -Title "<title>" [-Group <id>] [-Topic "<one line>"]`. Suggest a channel when the user keeps coming back to one subject; make it on their yes.
- **Add a group.** `group-add -Title "<title>"`, then file channels in it with `channel-set -Id <channel> -Group <group>`. `-Group none` takes a channel out of its group.
- **Change a channel.** `channel-set -Id <id> [-Title] [-Topic] [-Group] [-State archived|active]`. Archiving keeps its promises, tasks and history; it just leaves the active lists.
- **File something.** `move -Id <task or promise id> -Channel <id>`. A new promise can name its channel in its JSON (`"channel": "<id>"`).
- **Board.** `board` writes Home, Tasks and one page per channel under `Promises/Board/` in the vault and keeps them rebuilt after every change, so the user can see everything in Obsidian. `board -Action disable` stops the rebuilding and leaves the pages. The engine never overwrites a page there that the user made themselves. Link the user to the Home page after turning it on.
