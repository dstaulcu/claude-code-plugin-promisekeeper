# Self-test for the promise-keeper plugin hooks. Run on Windows from the repo root:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Hooks.ps1
# Builds a throwaway vault and fake transcripts in %TEMP%, runs each hook the way
# Claude Code does (JSON on stdin), and checks what comes back. Touches nothing else.

$ErrorActionPreference = 'Stop'
$scripts = Join-Path $PSScriptRoot '..\plugins\promise-keeper\hooks\scripts' | Resolve-Path
$root = Join-Path $env:TEMP ('pk-hook-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$vault = Join-Path $root 'Vault With Spaces'
$daily = Join-Path $vault 'Daily Notes'
New-Item -ItemType Directory -Path $daily -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $root 'data') -Force | Out-Null

$env:CLAUDE_PLUGIN_OPTION_VAULT_PATH = $vault
$env:CLAUDE_PLUGIN_OPTION_DAILY_NOTES_FOLDER = 'Daily Notes'
$env:CLAUDE_PLUGIN_OPTION_END_OF_SESSION_NUDGE = 'true'
$env:CLAUDE_PLUGIN_DATA = Join-Path $root 'data'

$failures = 0
function Check([string]$Name, [bool]$Ok) {
    if ($Ok) { Write-Host "PASS  $Name" } else { Write-Host "FAIL  $Name" -ForegroundColor Red; $script:failures++ }
}

function Invoke-Hook([string]$Script, $InputObject) {
    $json = $InputObject | ConvertTo-Json -Compress -Depth 10
    $out = $json | & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $scripts $Script)
    return (($out | Out-String).Trim())
}

function Add-ToolUse([string]$Transcript, [string]$Name, [hashtable]$ToolInput) {
    $entry = @{
        type    = 'assistant'
        message = @{ role = 'assistant'; content = @(@{ type = 'tool_use'; id = 'toolu_' + [guid]::NewGuid().ToString('N'); name = $Name; input = $ToolInput }) }
    }
    Add-Content -LiteralPath $Transcript -Value ($entry | ConvertTo-Json -Compress -Depth 10) -Encoding UTF8
}

function New-Transcript([string]$Id) {
    $path = Join-Path $root "$Id.jsonl"
    Add-Content -LiteralPath $path -Value '{"type":"user","message":{"role":"user","content":"hello"}}' -Encoding UTF8
    return $path
}


try {
    $cli = Join-Path $scripts '..\..\scripts\promises.ps1' | Resolve-Path
    $today = Get-Date -Format 'yyyy-MM-dd'
    function Get-StartContext([string]$Cwd, [string]$Id = 'x0') {
        $o = Invoke-Hook 'session-start.ps1' @{ session_id = $Id; hook_event_name = 'SessionStart'; source = 'startup'; cwd = $Cwd }
        return ($o | ConvertFrom-Json).hookSpecificOutput.additionalContext
    }

    # SessionStart, before promises are set up
    $ctx = Get-StartContext $root 's0'
    Check 'session-start names the vault' ($ctx -like "*$vault*")
    Check 'session-start names today''s note' ($ctx -like "*$today.md*")
    Check 'session-start gives the ISO week link' ($ctx -match '\[\[\d{4}-W\d{2}\]\]')
    Check 'session-start loads the vault skill and looks in the vault first' ($ctx -like '*promise-keeper:vault*' -and $ctx -like '*Look in the vault first*')
    Check 'session-start asks to log as you go' ($ctx -like '*as you go*')
    Check 'no promises yet: offers init' ($ctx -like '*Promises: not set up yet*' -and $ctx -like '* init*')
    Check 'no chores, digest or colleagues lines' ($ctx -notmatch '(?i)chore|digest|colleague|setup-vault')
    Check 'no promises yet: discover the vault before init' ($ctx -like '* discover *')
    Check 'no tags folder: no tag line' ($ctx -notlike '*Tag vocabulary*')

    # Tag vocabulary: every level of the tags folder (core and team registry folders)
    New-Item -ItemType Directory -Path (Join-Path $vault 'Tags\core\area'), (Join-Path $vault 'Tags\team-a\project') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $vault 'Tags\core\area\work.md'), "---`ntag: area/work`nglossary_hash: x`n---`n")
    [IO.File]::WriteAllText((Join-Path $vault 'Tags\team-a\project\p.md'), "---`ntag: project/p`nglossary_hash: y`n---`n")
    $ctx = Get-StartContext $root 's0t'
    Check 'session-start counts tags at every level' ($ctx -like '*Tag vocabulary: 2 tags under Tags (core 1, team 1, local 0)*')

    # Daily notes folder: when the setting's folder is not there, Obsidian's own setting is used
    $v2 = Join-Path $root 'Obsidian Laid Out'
    New-Item -ItemType Directory -Path (Join-Path $v2 '.obsidian'), (Join-Path $v2 'Journal') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $v2 '.obsidian\daily-notes.json'), '{"folder":"Journal"}')
    $env:CLAUDE_PLUGIN_OPTION_VAULT_PATH = $v2
    $ctx = Get-StartContext $root 's0d'
    Check 'daily notes folder falls back to Obsidian''s own setting' ($ctx -like ('*' + (Join-Path $v2 'Journal') + '\' + $today + '.md*'))
    $env:CLAUDE_PLUGIN_OPTION_VAULT_PATH = $vault

    # Set up promises, then SessionStart reports them
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $vault init
    Check 'init writes promises.json' (Test-Path -LiteralPath (Join-Path $vault 'Promises\promises.json'))
    $ctx = Get-StartContext $root 's0b'
    Check 'session-start counts active promises' ($ctx -like '*Promises: 1 active*')
    Check 'session-start gives the engine command line' ($ctx -like '*promises.ps1*-Config*promises.json*')
    Check 'session-start lists what is due today' ($ctx -like '*Due today: daily-notes*')
    Check 'session-start says the bundle is off' ($ctx -like '*Chief of Staff bundle: off*')

    # A missed promise from yesterday is raised in the first reply, with its fix
    $ledger = Join-Path $vault 'Promises\Promise Ledger.md'
    $y = (Get-Date).AddDays(-1).ToString('yyyy-MM-ddT09:00:00zzz')
    Add-Content -LiteralPath $ledger -Value "- $y | missed | daily-notes | vault=personal | detail=test" -Encoding UTF8
    $cfgPath = Join-Path $vault 'Promises\promises.json'
    $cfgText = [IO.File]::ReadAllText($cfgPath) -replace '"createdAt":\s*"[^"]*"', ('"createdAt": "' + (Get-Date).AddDays(-3).ToString('yyyy-MM-ddT09:00:00zzz') + '"')
    [IO.File]::WriteAllText($cfgPath, $cfgText)
    $ctx = Get-StartContext $root 's0c'
    Check 'missed promise goes in the first reply' ($ctx -like '*In your first reply*' -and $ctx -like '*Missed promise: daily-notes*')
    Check 'missed promise carries its one-step fix' ($ctx -like '*One step to fix:*Completed bullet*')

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfgPath bundle -Name chief-of-staff -Action enable | Out-Null
    $ctx = Get-StartContext $root 's0d'
    Check 'session-start says the bundle is on' ($ctx -like '*Chief of Staff bundle: on*audience-draft*morning-brief*')
    Check 'session-start says nothing about tasks when there are none' ($ctx -notlike '*Tasks:*')

    # A task ready for the user is named at session start
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfgPath task-add -Title 'Pick a paint color' -State ready -Detail 'Which grey?' | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfgPath task-add -Title 'Fix the gate' | Out-Null
    $ctx = Get-StartContext $root 's0e'
    Check 'session-start counts tasks by state' ($ctx -like '*Tasks: 1 ready for the user, 1 working, 0 stopped.*')
    Check 'session-start names the task ready for the user' ($ctx -like '*Ready for the user: task-1 Pick a paint color*Which grey?*' -and $ctx -like '*promise-keeper:tasks*')
    Check 'session-start names the task waiting for Claude' ($ctx -like '*Working, for Claude: task-2 Fix the gate (Main)*')

    # Stop: one edit is not enough
    $t1 = New-Transcript 's1'
    $stop1 = @{ session_id = 's1'; transcript_path = $t1; hook_event_name = 'Stop'; stop_hook_active = $false }
    Add-ToolUse $t1 'Edit' @{ file_path = 'C:\code\demo\a.ps1'; old_string = 'a'; new_string = 'b' }
    Check 'one edit does not nudge' ((Invoke-Hook 'stop-nudge.ps1' $stop1) -eq '')

    # Stop: a commit pushes it over the threshold
    Add-ToolUse $t1 'Bash' @{ command = 'git add -A && git commit -m "fix"' }
    $out = Invoke-Hook 'stop-nudge.ps1' $stop1
    Check 'edit + commit nudges' ($out -ne '' -and ($out | ConvertFrom-Json).decision -eq 'block')

    # Stop continued by the hook: never nudge again
    $stop1.stop_hook_active = $true
    Check 'stop_hook_active stays quiet' ((Invoke-Hook 'stop-nudge.ps1' $stop1) -eq '')
    $stop1.stop_hook_active = $false

    # More work right away: gap not reached
    Add-ToolUse $t1 'Bash' @{ command = 'git commit -am "more"' }
    Check 'second nudge waits for the gap' ((Invoke-Hook 'stop-nudge.ps1' $stop1) -eq '')

    # Writing the daily note resets the count
    $t2 = New-Transcript 's2'
    $stop2 = @{ session_id = 's2'; transcript_path = $t2; hook_event_name = 'Stop'; stop_hook_active = $false }
    Add-ToolUse $t2 'Write' @{ file_path = 'C:/code/demo/b.ps1'; content = 'x' }
    Add-ToolUse $t2 'Bash' @{ command = 'git commit -m "b"' }
    Add-ToolUse $t2 'Edit' @{ file_path = (Join-Path $daily ((Get-Date -Format 'yyyy-MM-dd') + '.md')).Replace('\', '/'); old_string = 'TBD'; new_string = 'done' }
    Check 'logged work does not nudge' ((Invoke-Hook 'stop-nudge.ps1' $stop2) -eq '')

    # Edits inside the vault are upkeep, not work
    $t3 = New-Transcript 's3'
    $stop3 = @{ session_id = 's3'; transcript_path = $t3; hook_event_name = 'Stop'; stop_hook_active = $false }
    1..4 | ForEach-Object { Add-ToolUse $t3 'Edit' @{ file_path = (Join-Path $vault "10-Projects\P\note$_.md"); old_string = 'a'; new_string = 'b' } }
    Check 'vault edits do not nudge' ((Invoke-Hook 'stop-nudge.ps1' $stop3) -eq '')

    # Turned off
    $env:CLAUDE_PLUGIN_OPTION_END_OF_SESSION_NUDGE = 'false'
    $t4 = New-Transcript 's4'
    Add-ToolUse $t4 'Bash' @{ command = 'git commit -m "x"' }
    Check 'nudge off stays quiet' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's4'; transcript_path = $t4; stop_hook_active = $false }) -eq '')
    $env:CLAUDE_PLUGIN_OPTION_END_OF_SESSION_NUDGE = 'true'

    # Writes in another vault the promises config lists are not work to log
    $teamVault = Join-Path $root 'Team Vault'
    New-Item -ItemType Directory -Path $teamVault -Force | Out-Null
    $cfg = [IO.File]::ReadAllText($cfgPath) | ConvertFrom-Json
    $cfg.vaults = @($cfg.vaults) + @([pscustomobject]@{ name = 'team'; path = $teamVault; scope = 'team' })
    [IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 12))
    $t14 = New-Transcript 's14'
    1..4 | ForEach-Object { Add-ToolUse $t14 'Write' @{ file_path = (Join-Path $teamVault "Decisions\d$_.md"); content = 'x' } }
    Check 'team vault writes do not nudge' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's14'; transcript_path = $t14; stop_hook_active = $false }) -eq '')
    $t15 = New-Transcript 's15'
    Add-ToolUse $t15 'Bash' @{ command = 'git commit -m "y"' }
    $out = Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's15'; transcript_path = $t15; stop_hook_active = $false }
    Check 'nudge asks to record the keep' ($out -ne '' -and ($out | ConvertFrom-Json).reason -like '*keep -Id daily-notes*')
    # Repo Tools pages
    $hasGit = [bool](Get-Command git -ErrorAction SilentlyContinue)
    if (-not $hasGit) {
        Write-Host 'SKIP  repo page checks (git not on PATH)'
    } else {
        $repoDir = Join-Path $root 'code\demo-repo'
        $subDir = Join-Path $repoDir 'src'
        New-Item -ItemType Directory -Path $subDir -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $repoDir 'README.md') -Value "# Demo Repo`n`nA demo." -Encoding ASCII
        $ErrorActionPreference = 'Continue'
        & git -C $repoDir init -q 2>$null | Out-Null
        & git -C $repoDir add -A 2>$null | Out-Null
        & git -C $repoDir -c user.name=Test -c user.email=test@example.invalid commit -q -m init 2>$null | Out-Null
        & git -C $repoDir remote add origin 'git@github.com:example/demo-repo.git' 2>$null | Out-Null
        $ErrorActionPreference = 'Stop'

        $tools = Join-Path $vault '30-Resources\Tools'
        New-Item -ItemType Directory -Path $tools -Force | Out-Null
        $today = Get-Date -Format 'yyyy-MM-dd'
        function Get-StartContext([string]$Cwd) {
            $o = Invoke-Hook 'session-start.ps1' @{ session_id = 'r0'; hook_event_name = 'SessionStart'; source = 'startup'; cwd = $Cwd }
            return ($o | ConvertFrom-Json).hookSpecificOutput.additionalContext
        }

        $ctx = Get-StartContext $subDir
        Check 'repo page missing is reported' ($ctx -like '*example/demo-repo*no Tools page*' -and $ctx -like '*demo-repo\readme.md*')
        Check 'missing page gets the remote link' ($ctx -like '*under the page*title*https://github.com/example/demo-repo)*')

        # Stop: once per session, even without other work
        $t6 = New-Transcript 's6'
        $stop6 = @{ session_id = 's6'; transcript_path = $t6; hook_event_name = 'Stop'; stop_hook_active = $false; cwd = $repoDir }
        $out = Invoke-Hook 'stop-nudge.ps1' $stop6
        Check 'missing repo page nudges at stop' ($out -ne '' -and ($out | ConvertFrom-Json).reason -like '*no Tools page*')
        Check 'repo page nudge only once per session' ((Invoke-Hook 'stop-nudge.ps1' $stop6) -eq '')

        # Stop: a write to the Tools folder settles it
        $t7 = New-Transcript 's7'
        Add-ToolUse $t7 'Write' @{ file_path = (Join-Path $tools 'demo-repo\readme.md'); content = 'x' }
        Check 'tools page write stays quiet' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's7'; transcript_path = $t7; stop_hook_active = $false; cwd = $repoDir }) -eq '')

        # Page matched by its repo: frontmatter, in a differently named folder, up to date
        $pageDir = Join-Path $tools 'Demo Repo Notes'
        New-Item -ItemType Directory -Path $pageDir -Force | Out-Null
        $page = Join-Path $pageDir 'readme.md'
        Set-Content -LiteralPath $page -Value "---`ntool: Demo Repo`nrepo: https://github.com/Example/demo-repo`nupdated: $today`n---`n# Demo Repo" -Encoding UTF8
        $ctx = Get-StartContext $repoDir
        Check 'repo page found by repo frontmatter' ($ctx -like '*Its Tools page is*Demo Repo Notes*')
        Check 'page without a remote link is reported' ($ctx -like '*no link to the remote yet*(https://github.com/example/demo-repo)*')
        $t10 = New-Transcript 's10'
        $out = Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's10'; transcript_path = $t10; stop_hook_active = $false; cwd = $repoDir }
        Check 'missing remote link nudges at stop' ($out -ne '' -and ($out | ConvertFrom-Json).reason -like '*no link to the remote*')

        # The link in the body settles it (the frontmatter repo: alone does not)
        Set-Content -LiteralPath $page -Value "---`ntool: Demo Repo`nrepo: https://github.com/Example/demo-repo`nupdated: $today`n---`n# Demo Repo`n`nRepo: [example/demo-repo](https://github.com/example/demo-repo)" -Encoding UTF8
        $ctx = Get-StartContext $repoDir
        Check 'page with a remote link is current' ($ctx -like '*Its Tools page is*Demo Repo Notes*' -and $ctx -notlike '*no link to the remote*')
        $t11 = New-Transcript 's11'
        Check 'current page with link: stop silent' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's11'; transcript_path = $t11; stop_hook_active = $false; cwd = $repoDir }) -eq '')

        # README newer than the page
        Set-Content -LiteralPath $page -Value "---`ntool: Demo Repo`nrepo: https://github.com/example/demo-repo`nupdated: 2000-01-01`n---`n# Demo Repo" -Encoding UTF8
        $ctx = Get-StartContext $repoDir
        Check 'stale repo page is reported' ($ctx -like '*last updated 2000-01-01*README changed*')
        $t8 = New-Transcript 's8'
        $out = Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's8'; transcript_path = $t8; stop_hook_active = $false; cwd = $repoDir }
        Check 'stale repo page nudges at stop' ($out -ne '' -and ($out | ConvertFrom-Json).reason -like '*refresh*')

        # readme_sync: off keeps the page but stops refreshes
        Set-Content -LiteralPath $page -Value "---`ntool: Demo Repo`nrepo: https://github.com/example/demo-repo`nupdated: 2000-01-01`nreadme_sync: off`n---`n# Demo Repo" -Encoding UTF8
        $ctx = Get-StartContext $repoDir
        Check 'readme_sync off is not stale' ($ctx -like '*Its Tools page is*' -and $ctx -notlike '*README changed*')
        Remove-Item -LiteralPath $pageDir -Recurse -Force

        # Listed under "Not documented" in the index: nothing said
        Set-Content -LiteralPath (Join-Path $tools 'Code Projects Index.md') -Value "# Code Projects Index`n`n## Not documented`n``scratch``, ``demo-repo``" -Encoding UTF8
        $ctx = Get-StartContext $repoDir
        Check 'not-documented repo is skipped' ($ctx -notlike '*Git repo for this session*')
        Remove-Item -LiteralPath (Join-Path $tools 'Code Projects Index.md') -Force

        # Feature switched off
        $env:CLAUDE_PLUGIN_OPTION_REPO_TOOL_PAGES = 'false'
        $ctx = Get-StartContext $repoDir
        Check 'repo_tool_pages off is silent' ($ctx -notlike '*Git repo for this session*')
        $t9 = New-Transcript 's9'
        Check 'repo_tool_pages off: stop silent' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's9'; transcript_path = $t9; stop_hook_active = $false; cwd = $repoDir }) -eq '')
        Remove-Item Env:\CLAUDE_PLUGIN_OPTION_REPO_TOOL_PAGES

        # Not a repo: nothing said
        $ctx = Get-StartContext $daily
        Check 'outside a repo: no repo line' ($ctx -notlike '*Git repo for this session*')
    }

    # vault_path names a missing folder: says how to fix it, stop silent
    $missing = Join-Path $root 'No Vault Here'
    $env:CLAUDE_PLUGIN_OPTION_VAULT_PATH = $missing
    $out = Invoke-Hook 'session-start.ps1' @{ session_id = 's12'; hook_event_name = 'SessionStart'; source = 'startup' }
    $ctx = ($out | ConvertFrom-Json).hookSpecificOutput.additionalContext
    Check 'missing vault folder is named' ($ctx -like '*no folder there*' -and $ctx.Contains($missing))
    Check 'missing vault folder: no daily note line' ($ctx -notlike '*Today''s daily note*')
    Check 'missing vault folder: stop silent' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's12'; transcript_path = $t1; stop_hook_active = $false }) -eq '')

    # vault_path names an empty folder: never write into it
    $emptyVault = Join-Path $root 'Empty Vault'
    New-Item -ItemType Directory -Path $emptyVault -Force | Out-Null
    $env:CLAUDE_PLUGIN_OPTION_VAULT_PATH = $emptyVault
    $out = Invoke-Hook 'session-start.ps1' @{ session_id = 's13'; hook_event_name = 'SessionStart'; source = 'startup' }
    $ctx = ($out | ConvertFrom-Json).hookSpecificOutput.additionalContext
    Check 'empty vault folder is reported' ($ctx -like '*empty folder*')
    $t13 = New-Transcript 's13'
    Add-ToolUse $t13 'Bash' @{ command = 'git commit -m "x"' }
    Add-ToolUse $t13 'Write' @{ file_path = 'C:/code/demo/d.ps1'; content = 'x' }
    Check 'empty vault folder: stop silent' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's13'; transcript_path = $t13; stop_hook_active = $false }) -eq '')
    Check 'empty vault folder is left empty' (@(Get-ChildItem -LiteralPath $emptyVault -Force).Count -eq 0)

    # No vault configured: a one-time pointer, then both hooks silent
    $env:CLAUDE_PLUGIN_OPTION_VAULT_PATH = ''
    $out = Invoke-Hook 'session-start.ps1' @{ session_id = 's5'; hook_event_name = 'SessionStart'; source = 'startup' }
    Check 'no vault: first session says so once' ($out -ne '' -and ($out | ConvertFrom-Json).hookSpecificOutput.additionalContext -like '*vault_path setting is empty*')
    Check 'no vault: later sessions silent' ((Invoke-Hook 'session-start.ps1' @{ session_id = 's5b' }) -eq '')
    Check 'no vault: stop silent' ((Invoke-Hook 'stop-nudge.ps1' @{ session_id = 's5'; transcript_path = $t1; stop_hook_active = $false }) -eq '')
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item Env:\CLAUDE_PLUGIN_OPTION_VAULT_PATH, Env:\CLAUDE_PLUGIN_OPTION_DAILY_NOTES_FOLDER, Env:\CLAUDE_PLUGIN_OPTION_END_OF_SESSION_NUDGE, Env:\CLAUDE_PLUGIN_OPTION_REPO_TOOL_PAGES, Env:\CLAUDE_PLUGIN_DATA -ErrorAction SilentlyContinue
}

if ($failures -gt 0) { Write-Host "$failures check(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All hook checks passed'
exit 0
