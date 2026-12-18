# SessionStart hook: tell the session where the vault, today's daily note and the promises
# are, raise any missed promise with its one-step fix (so it lands in the first reply), and
# say whether the Chief of Staff bundle is on.
# With no vault, says once how to point the plugin at one. Never blocks: every error exits 0.
# Windows PowerShell 5.1 compatible, ASCII-only.

$ErrorActionPreference = 'Stop'
try {
    . (Join-Path $PSScriptRoot 'common.ps1')
    $hook = Read-HookInput

    $vault = Get-VaultRoot
    if (-not $vault) {
        $setup = Get-VaultSetupState
        if (-not $setup) { exit 0 }
        $how = 'Mention it once in this session, in one line and without interrupting the user''s task'
        $msg = $null
        switch ($setup.State) {
            'unset' {
                $marker = Join-Path (Split-Path (Get-StateFolder) -Parent) 'setup-hint-shown'
                if (-not (Test-Path -LiteralPath $marker)) {
                    New-Item -ItemType File -Path $marker -Force | Out-Null
                    $msg = "The promise-keeper plugin is installed, but its vault_path setting is empty, so its hooks are off. This note is shown only once. $how`: they can point it at their Obsidian vault in /plugin (pick promise-keeper, set the vault folder)."
                }
            }
            'missing' { $msg = "The promise-keeper plugin's vault_path is set to $($setup.Path), but there is no folder there, so its hooks are off. $how`: they can fix the vault folder in /plugin (pick promise-keeper)." }
            'empty' { $msg = "The promise-keeper plugin's vault_path is set to $($setup.Path), which is an empty folder, so its hooks are off. $how`: Promise Keeper never writes into an empty folder; they can open the folder as a vault in Obsidian first, or point the plugin at their existing vault in /plugin." }
        }
        if ($msg) { Write-HookJson @{ hookSpecificOutput = @{ hookEventName = 'SessionStart'; additionalContext = $msg } } }
        exit 0
    }

    $now = Get-Date
    $dailyFolder = Get-DailyNotesFolder -Vault $vault
    $note = Join-Path $dailyFolder ($now.ToString('yyyy-MM-dd') + '.md')
    $state = if (Test-Path -LiteralPath $note) { 'exists' } else { 'not created yet' }
    $week = Get-IsoWeekLabel -Date $now
    $tagsFolder = Get-PluginOption -Key 'proposed_tags_folder' -Default 'Tags/_local'
    $pluginRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $cli = Join-Path (Join-Path $pluginRoot 'scripts') 'promises.ps1'

    $lines = @(
        'Promise Keeper is on for this session.',
        "Vault: $vault",
        "Today's daily note: $note ($state; week link [[$week]]).",
        "Proposed tags go in: $tagsFolder/<facet>/<name>.md",
        'Before you read or write anything in the vault, load the promise-keeper:vault skill and follow it. Look in the vault first for facts about the user, their people, projects, devices and decisions before answering from general knowledge or asking them, and say which came from the vault.',
        'As this session does meaningful work or reaches decisions, log them as tagged bullets in today''s daily note as you go, not in a batch at the end.',
        'Do not log trivia, secrets, or anything the user asks to keep out of the vault.'
    )

    # Promises: where the config is, how to call the engine, and what was missed.
    $lib = Import-PromiseLibrary
    if ($lib) {
        . $lib
        # Tags: count every tag page under the tags folder, all levels (core, teams, local).
        try {
            $tagsRoot = Get-PkTagsRoot -Vault $vault -ProposedFolder $tagsFolder -NoScan
            if ($tagsRoot) {
                $c = Get-PkTagCounts (Get-PkTagIndex -Vault $vault -TagsRoot $tagsRoot -ProposedFolder $tagsFolder)
                $lines += "Tag vocabulary: $($c.total) tags under $tagsRoot (core $($c.core), team $($c.team), local $($c.local)). Before you tag, list them with the engine's tags command (it walks every subfolder, so team and nested tags are included) and reuse one before proposing a new one."
            }
        } catch { }
        $configPath = Get-PluginOption -Key 'promises_file'
        if ($configPath) { $configPath = [Environment]::ExpandEnvironmentVariables($configPath) } else { $configPath = Get-PkDefaultConfigPath $vault }
        $run = "powershell -NoProfile -ExecutionPolicy Bypass -File ""$cli"" -Config ""$configPath"""
        if (Test-Path -LiteralPath $configPath -PathType Leaf) {
            try {
                $cfg = Read-PkConfig $configPath
                $rows = Get-PkReport $cfg $now.ToString('yyyy-MM-dd')
                $active = @($rows | Where-Object { $_.State -eq 'active' })
                $lines += "Promises: $($active.Count) active, kept in $configPath; ledger $($cfg.ledger). Run the engine as: $run <command>. Load the promise-keeper:promise skill before you keep, add or change one."
                $due = @($active | Where-Object { $_.Status -eq 'due' } | ForEach-Object { $_.Id })
                if ($due.Count -gt 0) { $lines += "Due today: $($due -join ', '). After the write that keeps one, record it with: keep -Id <id> -Note <vault-relative path>." }
                $brief = Format-PkBrief $rows
                if ($brief.Count -gt 0) {
                    $lines += 'In your first reply, before anything else and in a line or two, tell the user about these missed promises and offer the one-step fix; do not wait for them to ask:'
                    $lines += $brief
                }
                $suggested = @($rows | Where-Object { $_.State -eq 'suggested' } | ForEach-Object { $_.Id })
                if ($suggested.Count -gt 0) { $lines += "Suggested promises waiting for the user's yes: $($suggested -join ', '). Nothing is written for them until the user says yes (then set-state -State active)." }
                $taskLines = Format-PkBoardBrief $cfg $rows $now.Date
                if ($taskLines.Count -gt 0) {
                    $lines += $taskLines
                    $lines += 'If the user asks what needs them, start with the tasks ready for them. Load the promise-keeper:tasks skill before you add, move or close a task.'
                }
                if ($cfg.board.enabled -eq $true) { $lines += "Board pages in the vault: $($cfg.board.folder)/Home.md, Tasks.md and Channels/. The engine rebuilds them; never edit them by hand." }
                if (Test-PkBundleEnabled $cfg 'chief-of-staff') {
                    $lines += 'Chief of Staff bundle: on. Draft for an audience with /promise-keeper:audience-draft and lay out the day with /promise-keeper:morning-brief when asked. Enrich what the user says from the vault; never replace it.'
                } else {
                    $lines += 'Chief of Staff bundle: off (the user can turn it on with /promise-keeper:promises bundle chief-of-staff on).'
                }
            } catch {
                $lines += "Promises: the config at $configPath could not be read ($($_.Exception.Message)). Tell the user in one line; do not rewrite it."
            }
        } else {
            $lines += "Promises: not set up yet. Once in this session, in one line, offer to set them up. On the user's yes, first run: $run -Vault ""$vault"" discover (read-only), tell them in a line or two what it found, ask only about what it lists as missing, then run: $run -Vault ""$vault"" init"
        }
    }

    # The Tools page for the git repo this session runs in, if any.
    $cwd = ''
    if ($hook -and $hook.cwd) { $cwd = [string]$hook.cwd } else { $cwd = (Get-Location).Path }
    $repoPage = $null
    try { $repoPage = Get-RepoPageStatus -Vault $vault -Path $cwd } catch { $repoPage = $null }
    if ($repoPage) {
        $slug = $repoPage.Repo.Slug
        $webUrl = $repoPage.Repo.WebUrl
        $linkLine = ''
        if ($webUrl) { $linkLine = "Repo: [$slug]($webUrl)" }
        switch ($repoPage.State) {
            'missing' {
                $lines += "Git repo for this session: $slug. It has no Tools page in the vault yet. Once in this session, without interrupting the user's task, create $($repoPage.Page) from the repo's README as the vault skill's repo pages reference says, and add it to the Code Projects Index."
                if ($linkLine) { $lines[-1] += " Put this link to the remote under the page's title: $linkLine" }
                else { $lines[-1] += ' The repo has no hosted remote, so the page gets no repo link.' }
            }
            'stale' {
                $lines += "Git repo for this session: $slug. Its Tools page $($repoPage.Page) was last updated $($repoPage.Updated), and the README changed on $($repoPage.Repo.ReadmeDate). Once in this session, refresh the page's summary from the README, keeping the user's own sections."
                if ($repoPage.NeedsLink -and $linkLine) { $lines[-1] += " The page has no link to the remote yet: add $linkLine under its title at the same time." }
            }
            'namesake' {
                $lines += "Git repo for this session: $slug. $($repoPage.Page) exists but names a different repo, so this repo has no Tools page. If the session changes the repo in a way worth noting, ask the user where its page should go."
            }
            default {
                if ($repoPage.NeedsLink -and $linkLine) {
                    $lines += "Git repo for this session: $slug. Its Tools page is $($repoPage.Page), and it has no link to the remote yet. Once in this session, without interrupting the user's task, add $linkLine under the page's title as the vault skill's repo pages reference says (a one-line edit), and note repo changes worth noting there."
                } else {
                    $lines += "Git repo for this session: $slug. Its Tools page is $($repoPage.Page); note repo changes worth noting there."
                }
            }
        }
    }

    Write-HookJson @{
        hookSpecificOutput = @{
            hookEventName     = 'SessionStart'
            additionalContext = ($lines -join "`n")
        }
    }
    exit 0
} catch {
    exit 0
}
