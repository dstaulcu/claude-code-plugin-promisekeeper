# Vault layout

A PARA-style vault. Folder names below are the defaults; the daily notes folder can be changed in the plugin settings (`daily_notes_folder`). Promise Keeper works with an existing vault; it does not create one.

```
<vault>/
  00-Inbox/            unsorted drops: PDFs, clippings, quick captures
  10-Projects/         one folder per project, holding its hub note and working notes
    <Project Name>/
      <Project Name>.md    the hub note (plan, key dates, steps, to-dos)
      <other notes>.md     requirements, designs, sub-ideas
  20-Areas/            ongoing responsibilities with no end date, a subfolder per area
    Home/
      Devices/         one note per device, grouped in subfolders
        Appliances/  Computers/  Gear/  Vehicles/  Wearables/
    <Area>/            other areas, each with its own notes or tooling
  30-Resources/        reference material
    Tools/             tool knowledge base
      <repo-name>/readme.md     one folder per code repo (folder name = repo name)
      <Tool>.md                 flat notes for tools that are not repos
      Code Projects Index.md    map of all repos, grouped by theme
    Prompts/           reusable prompts
  40-Archive/          finished or dropped projects and areas (move only when asked), and old daily notes
    Daily Notes/<year>/Week of YYYY-MM-DD/   daily notes older than the keep window, grouped by the week's Sunday
  Daily Notes/         the current week and the last few full weeks (daily_keep_weeks, default 4), flat
  Promises/            promises.json (the promises and vaults) and Promise Ledger.md (one line per keep or miss), written by the promises script
  Tags/                one tag page per tag (imported by the Tag Registry Client plugin)
    core/<facet>/<name>.md
    <team path>/<facet>/<name>.md
  Templates/           Obsidian templates (Daily.md is the daily note template)
  Scheduled Agents/    output of the Scheduled Agents plugin (written by that plugin, not by you)
  .obsidian/           Obsidian settings and plugin data: never edit unless asked
```

Notes:

- Old daily notes may be filed into `40-Archive/Daily Notes/<year>/Week of <Sunday's date>/`; the daily notes folder keeps the current week and the last few full weeks as flat notes. Always write today's note at the top level of the daily notes folder. When looking for an older note, search the archive too (and the `Week of` folders in a vault that has not been archived yet). Link a daily note by its date alone, `[[2026-12-05]]`, never by its folder path, so the link survives archiving.
- Repo notes are named `readme.md` inside a folder named after the repo, so link them with a path and alias: `[[30-Resources/Tools/<repo>/readme|<Display Name>]]`.
- Person pages are tag pages with facet `person` (`Tags/_local/person/<name>.md`). The audience-draft skill reads them to learn about a reader.
- Hidden folders other than `.obsidian` (for example plugin caches such as `.smart-env`) belong to plugins. Leave them alone.
- Files with ` (previous)` or ` (previous 2)` in the name are older copies kept for the user to review. Don't edit them, and don't treat them as current. New conflict copies never use parentheses: see the conflicts rule in the vault skill.
- A team vault (listed in `Promises/promises.json` with scope `team`, often on a shared drive) is a separate vault the team shares. Promise Keeper writes there only for a promise that names it, only team-appropriate content, and only by appending (see the promises skill).
- If the vault sits in a synced folder (Google Drive, OneDrive, Obsidian Sync), write each file once and avoid rapid rewrites that create sync conflicts.

Use links liberally: a daily note bullet can link `[[Project Name]]`, a hub note links the day it started `[[YYYY-MM-DD]]`, a tool note links the Code Projects Index.
