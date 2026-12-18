# Self-test for the promises engine (scripts/promises.ps1 and promise-lib.ps1). Run on
# Windows from the repo root:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Promises.ps1
# Builds throwaway vaults in %TEMP%, runs the command line the way a session does, and
# checks the config, the ledger and the notes. Touches nothing else. Covers the
# requirements' acceptance checks (section 9) that do not need a live Claude session.

$ErrorActionPreference = 'Stop'
$scriptsDir = Join-Path $PSScriptRoot '..\plugins\promise-keeper\scripts' | Resolve-Path
$cli = Join-Path $scriptsDir 'promises.ps1'
$root = Join-Path $env:TEMP ('pk-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$vault = Join-Path $root 'My Vault'
$team = Join-Path $root 'Team Vault'
New-Item -ItemType Directory -Path (Join-Path $vault 'Daily Notes') -Force | Out-Null
New-Item -ItemType Directory -Path $team -Force | Out-Null
$cfgPath = Join-Path $vault 'Promises\promises.json'
$ledger = Join-Path $vault 'Promises\Promise Ledger.md'
$today = Get-Date -Format 'yyyy-MM-dd'
$env:PROMISE_KEEPER_USER = 'Test User'
Remove-Item Env:\CLAUDE_PLUGIN_OPTION_VAULT_PATH, Env:\CLAUDE_PLUGIN_OPTION_PROMISES_FILE -ErrorAction SilentlyContinue

$failures = 0
function Check([string]$Name, [bool]$Ok) {
    if ($Ok) { Write-Host "PASS  $Name" } else { Write-Host "FAIL  $Name" -ForegroundColor Red; $script:failures++ }
}

# Runs the command line; returns its output and exit code.
function Invoke-Pk {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
    # The CLI writes refusals to stderr; with 'Stop' that would end this script, so take
    # stderr as output here and let the checks judge it.
    $ErrorActionPreference = 'Continue'
    $out = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $cli -Config $cfgPath @Rest 2>&1
    $code = $LASTEXITCODE
    # Stderr lines come back as error records; keep their plain text so a long message is not
    # wrapped at the console width.
    $lines = @($out | ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { [string]$_ } })
    return [pscustomobject]@{ Out = (($lines -join "`n").Trim()); Code = $code }
}

function Write-Json([string]$Name, $Object) {
    $p = Join-Path $root $Name
    [IO.File]::WriteAllText($p, ($Object | ConvertTo-Json -Depth 12))
    return $p
}

function Get-Ledger { return [IO.File]::ReadAllText($ledger) }
function Get-Row([string]$Id) { return ((Invoke-Pk report -Format json).Out | ConvertFrom-Json) | Where-Object { $_.Id -eq $Id } }

try {
    # ---- Set up ----
    $ErrorActionPreference = 'Continue'
    $r = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $vault init 2>&1
    $ErrorActionPreference = 'Stop'
    Check 'init writes promises.json' (Test-Path -LiteralPath $cfgPath)
    Check 'init starts the ledger' (Test-Path -LiteralPath $ledger)
    $cfg = [IO.File]::ReadAllText($cfgPath) | ConvertFrom-Json
    Check 'config carries a schema version' ($cfg.schemaVersion -eq 3 -and @($cfg.promises)[0].schemaVersion -eq 3)
    Check 'init starts with the Main channel and no tasks' (@($cfg.channels).Count -eq 1 -and @($cfg.channels)[0].id -eq 'main' -and @($cfg.tasks).Count -eq 0 -and @($cfg.promises)[0].channel -eq 'main')
    Check 'init adds the daily-notes promise, active' (@($cfg.promises)[0].id -eq 'daily-notes' -and @($cfg.promises)[0].state -eq 'active')
    Check 'init does it once' ((Invoke-Pk init).Out -like 'Already set up*')
    Check 'bundle is off by default' ((Invoke-Pk bundle -Name chief-of-staff -Action status).Out -like '*off*')
    Check 'with the bundle off, no Chief of Staff promises' ((Invoke-Pk list).Out -notlike '*cos-*')

    # ---- Keeping, with evidence ----
    Check 'today''s promise starts due' ((Get-Row 'daily-notes').Status -eq 'due')
    $r = Invoke-Pk keep -Id daily-notes -Note "Daily Notes/$today.md"
    Check 'keep without the note records a miss (exit 3)' ($r.Code -eq 3 -and $r.Out -like 'Missed*')
    Check 'the miss is in the ledger with the reason' ((Get-Ledger) -match "\| missed \| daily-notes \|.*note is not there")
    Check 'a failed write shows as missed in the report' ((Get-Row 'daily-notes').Status -eq 'missed')

    $note = Join-Path $vault "Daily Notes\$today.md"
    [IO.File]::WriteAllText($note, "---`ntags: [type/daily]`n---`n### Completed`n- Built the thing #project/demo`n")
    $r = Invoke-Pk keep -Id daily-notes -Note "Daily Notes/$today.md"
    Check 'keep after the write records kept (exit 0)' ($r.Code -eq 0 -and $r.Out -like 'Kept*')
    $kept = ((Get-Ledger) -split "`n") | Where-Object { $_ -match '\| kept \| daily-notes \|' } | Select-Object -Last 1
    Check 'kept line carries evidence: link, hash and who' ($kept -match "note=\[\[Daily Notes/$today\]\]" -and $kept -match 'sha=[0-9a-f]{12}' -and $kept -match 'by=Test User')
    Check 'the report shows it kept, with the evidence link' ((Get-Row 'daily-notes').Status -eq 'kept' -and @((Get-Row 'daily-notes').Evidence) -contains "[[Daily Notes/$today]]")
    Check 'markdown report lists it under Kept' ((Invoke-Pk report).Out -match '(?s)## Kept.*daily-notes')

    [IO.File]::WriteAllText($note, "---`ntags: [type/daily]`n---`n### Completed`n")
    $r = Invoke-Pk keep -Id daily-notes -Note "Daily Notes/$today.md"
    Check 'a note that fails the definition of kept is a miss' ($r.Code -eq 3 -and $r.Out -like '*fewer than*')
    [IO.File]::WriteAllText($note, "### Completed`n- Built the thing`n")
    [void](Invoke-Pk keep -Id daily-notes -Note "Daily Notes/$today.md")
    Check 'a keep right after a miss counts as kept' ((Get-Row 'daily-notes').Status -eq 'kept')

    # ---- The vault boundary ----
    Check 'a note outside the vault is refused' ((Invoke-Pk keep -Id daily-notes -Note '..\outside.md').Code -eq 1)
    Check 'a hidden folder is refused' ((Invoke-Pk keep -Id daily-notes -Note '.obsidian/x.md').Code -eq 1)

    # ---- Adding a promise, routing and sign-off (team vault) ----
    $cfgObj = [IO.File]::ReadAllText($cfgPath) | ConvertFrom-Json
    $cfgObj.vaults = @($cfgObj.vaults) + @([pscustomobject]@{ name = 'team'; path = $team; scope = 'team' })
    [IO.File]::WriteAllText($cfgPath, ($cfgObj | ConvertTo-Json -Depth 12))

    $bad = Write-Json 'bad.json' @{ id = 'leak'; description = 'Personal notes to the team'; class = 'personal'; vaults = @('team'); cadence = 'on-demand'; kept = @{ description = 'x' } }
    $r = Invoke-Pk add -File $bad
    Check 'a personal promise routed to a team vault is refused' ($r.Code -eq 1 -and $r.Out -like '*Personal content never goes*')
    Check '... and is not added' ((Invoke-Pk list).Out -notlike '*leak*')

    $entry = Write-Json 'team.json' @{
        id = 'team-decisions'; description = 'Append each team decision to the decision log.'; promisee = 'the team'; class = 'team'
        vaults = @('team'); cadence = 'event'; events = @('decision')
        kept = @{ description = 'The log gains a bullet.'; check = @{ path = 'Decisions/Decision Log.md'; contains = @('- '); minLines = 1 } }
        fix = 'Append the decision with the append command.'
    }
    $r = Invoke-Pk add -File $entry
    Check 'add takes a valid promise' ($r.Code -eq 0 -and (Invoke-Pk list).Out -like '*team-decisions*active*')
    Check 'add writes a created line to the ledger' ((Get-Ledger) -match '\| created \| team-decisions \|')
    Check 'an event promise is not due before its event' ((Get-Row 'team-decisions').Status -eq 'not due')
    [void](Invoke-Pk due -Id team-decisions -Detail 'picked option B')
    Check 'after the event it is due' ((Get-Row 'team-decisions').Status -eq 'due')

    $text = Join-Path $root 'decision.txt'
    [IO.File]::WriteAllText($text, "- $today`: We use option B (Test User, cheaper)")
    $log = Join-Path $team 'Decisions\Decision Log.md'
    $r = Invoke-Pk append -Id team-decisions -Note 'Decisions/Decision Log.md' -TextFile $text
    Check 'a shared-vault write without sign-off is refused (exit 2)' ($r.Code -eq 2 -and $r.Out -like '*-SignedOffBy*')
    Check '... and nothing is written' (-not (Test-Path -LiteralPath $log))

    $r = Invoke-Pk append -Id team-decisions -Note 'Decisions/Decision Log.md' -TextFile $text -SignedOffBy 'Test User'
    Check 'with sign-off the append is kept' ($r.Code -eq 0 -and $r.Out -like 'Kept*')
    $logText = [IO.File]::ReadAllText($log)
    Check 'the team write carries attribution' ($logText -like '*kept by Test User*promise team-decisions*')
    Check 'the ledger records the sign-off' ((Get-Ledger) -match '\| kept \| team-decisions \|.*signoff=Test User')
    Check 'the event promise now shows kept' ((Get-Row 'team-decisions').Status -eq 'kept')

    [IO.File]::WriteAllText($text, "- $today`: We ship Friday")
    [void](Invoke-Pk append -Id team-decisions -Note 'Decisions/Decision Log.md' -TextFile $text -SignedOffBy 'Test User')
    $logText2 = [IO.File]::ReadAllText($log)
    Check 'append never overwrites what was there' ($logText2.StartsWith($logText) -and $logText2 -like '*We ship Friday*')

    [IO.File]::WriteAllText($text, "- Dentist moved to Tuesday #area/health")
    $r = Invoke-Pk append -Id team-decisions -Note 'Decisions/Decision Log.md' -TextFile $text -SignedOffBy 'Test User'
    Check 'personal-tagged text never goes to the team vault' ($r.Code -eq 2 -and $r.Out -like '*area/health*')
    Check '... and the team note is unchanged' ([IO.File]::ReadAllText($log) -eq $logText2)

    # A forced write failure: the note's folder is a file, so the append cannot happen.
    [void](Invoke-Pk due -Id team-decisions)
    [IO.File]::WriteAllText((Join-Path $team 'Blocked'), 'a file where a folder should be')
    [IO.File]::WriteAllText($text, "- $today`: Another decision")
    $r = Invoke-Pk append -Id team-decisions -Note 'Blocked/Decision Log.md' -TextFile $text -SignedOffBy 'Test User'
    Check 'a forced write failure is not kept' ($r.Code -ne 0)
    Check 'a forced write failure shows as missed in the report' ((Get-Row 'team-decisions').Status -eq 'missed')

    # ---- Evidence: a kept line with no evidence counts as missed ----
    $od = Write-Json 'od.json' @{ id = 'on-demand-check'; description = 'Something on request.'; cadence = 'on-demand'; kept = @{ description = 'A note exists.' } }
    [void](Invoke-Pk add -File $od)
    Add-Content -LiteralPath $ledger -Value ("- " + (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz') + " | kept | on-demand-check | by=someone") -Encoding UTF8
    Check 'a kept line without evidence counts as missed' ((Get-Row 'on-demand-check').Status -eq 'missed')

    # ---- Lifecycle and renegotiation ----
    [void](Invoke-Pk set-state -Id on-demand-check -State paused -Reason 'not now')
    Check 'pause' ((Get-Row 'on-demand-check').Status -eq 'paused')
    $r = Invoke-Pk keep -Id on-demand-check -Note "Daily Notes/$today.md"
    Check 'a paused promise is not kept' ($r.Code -eq 1)
    [void](Invoke-Pk set-state -Id on-demand-check -State active)
    Check 'resume' ((Get-Row 'on-demand-check').State -eq 'active' -and (Get-Ledger) -match '\| resumed \| on-demand-check \|')

    $changes = Write-Json 'changes.json' @{ cadence = 'weekly'; description = 'Something every week.' }
    $r = Invoke-Pk renegotiate -Id on-demand-check -File $changes -Reason 'weekly suits better'
    Check 'renegotiate changes the terms' ($r.Code -eq 0 -and (Get-Row 'on-demand-check').Cadence -eq 'weekly')
    $shown = (Invoke-Pk show -Id on-demand-check).Out | ConvertFrom-Json
    $reneg = @($shown.history) | Where-Object { $_.change -eq 'renegotiated' } | Select-Object -Last 1
    Check 'renegotiating keeps the old terms in the history' ($reneg.oldTerms.cadence -eq 'on-demand' -and $reneg.oldTerms.description -eq 'Something on request.' -and $reneg.reason -eq 'weekly suits better')
    Check 'renegotiating is in the ledger' ((Get-Ledger) -match '\| renegotiated \| on-demand-check \|.*changed')
    $badChange = Write-Json 'badchange.json' @{ id = 'other' }
    Check 'renegotiation cannot change the id' ((Invoke-Pk renegotiate -Id on-demand-check -File $badChange).Code -eq 1)

    $r = Invoke-Pk set-state -Id on-demand-check -State retired
    Check 'the old state name retired archives the promise' ($r.Code -eq 0 -and (Get-Row 'on-demand-check').State -eq 'archived' -and (Get-Ledger) -match '\| archived \| on-demand-check \|')
    Check 'an archived promise cannot come back' ((Invoke-Pk set-state -Id on-demand-check -State active).Code -eq 1)

    $prop = Write-Json 'prop.json' @{ id = 'maybe-later'; description = 'An idea.'; cadence = 'daily'; state = 'suggested'; kept = @{ description = 'x' } }
    [void](Invoke-Pk add -File $prop)
    Check 'a suggested promise writes nothing and is not due' ((Get-Row 'maybe-later').Status -eq 'suggested' -and (Invoke-Pk keep -Id maybe-later -Note "Daily Notes/$today.md").Code -eq 1)

    # ---- Bundle ----
    $r = Invoke-Pk bundle -Name chief-of-staff -Action enable
    Check 'enabling the bundle adds its promises' ($r.Out -like '*cos-morning-brief*cos-follow-ups*cos-slipping*')
    $day = (Invoke-Pk show -Id cos-morning-brief).Out | ConvertFrom-Json
    Check 'bundle templates follow the daily notes folder' ($day.kept.check.path -eq 'Daily Notes/{date}.md')
    Check 'a bundle promise that depends on a kept one is not at risk' (@((Get-Row 'cos-morning-brief').AtRisk).Count -eq 0)
    $r = Invoke-Pk bundle -Name chief-of-staff -Action disable
    Check 'disabling the bundle pauses its promises' ((Get-Row 'cos-morning-brief').State -eq 'paused' -and (Invoke-Pk bundle -Name chief-of-staff -Action status).Out -like '*off*')
    $r = Invoke-Pk bundle -Name chief-of-staff -Action enable
    Check 're-enabling resumes them without duplicates' ((Get-Row 'cos-morning-brief').State -eq 'active' -and @(((Invoke-Pk list).Out -split "`n") | Where-Object { $_ -like 'cos-morning-brief*' }).Count -eq 1)

    # ---- Periods, health, broken and at risk (fixed clock) ----
    $vault2 = Join-Path $root 'Vault Two'
    New-Item -ItemType Directory -Path (Join-Path $vault2 'Daily Notes') -Force | Out-Null
    $cfg2 = Join-Path $vault2 'Promises\promises.json'
    $env:PROMISE_KEEPER_NOW = '2026-03-02T08:00:00-05:00'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $vault2 init | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfg2 bundle -Name chief-of-staff -Action enable | Out-Null
    foreach ($d in @('2026-03-02', '2026-03-03')) {
        $env:PROMISE_KEEPER_NOW = "${d}T20:00:00-05:00"
        [IO.File]::WriteAllText((Join-Path $vault2 "Daily Notes\$d.md"), "### Completed`n- Work`n")
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfg2 keep -Id daily-notes -Note "Daily Notes/$d.md" | Out-Null
    }
    $env:PROMISE_KEEPER_NOW = '2026-03-07T09:00:00-05:00'
    $rows = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfg2 report -Format json | Out-String) | ConvertFrom-Json
    $dn = $rows | Where-Object { $_.Id -eq 'daily-notes' }
    Check 'missed days count against health' ($dn.Rate7 -eq 40 -and $dn.LastKept -eq '2026-03-03')
    Check 'three misses in a row is broken' ($dn.Broken -eq $true -and $dn.MissStreak -eq 3)
    Check 'yesterday''s miss stays open today' ($dn.PrevStatus -eq 'missed' -and $dn.Status -eq 'due')
    $cdv = $rows | Where-Object { $_.Id -eq 'cos-morning-brief' }
    Check 'a promise that depends on a missed one is at risk' (@($cdv.AtRisk) -contains 'daily-notes')
    $brief = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfg2 report -Format brief | Out-String)
    Check 'the brief raises the miss with its fix' ($brief -like '*Missed promise: daily-notes for 2026-03-06*One step to fix:*')
    Check 'the brief suggests renegotiating a broken promise' ($brief -like '*renegotiating or retiring*')
    $md = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $cfg2 report -Date 2026-03-03 | Out-String)
    Check 'report for a past date' ($md -match '(?s)## Kept.*daily-notes')
    Remove-Item Env:\PROMISE_KEEPER_NOW

    # ---- Verify (scheduled check by path) ----
    $r = Invoke-Pk verify -Id daily-notes
    Check 'verify records kept for a note that meets the definition' ($r.Code -eq 0 -and $r.Out -like 'Kept: daily-notes*')

    # ---- Migration ----
    $old = Join-Path $root 'old\promises.json'
    New-Item -ItemType Directory -Path (Split-Path $old) -Force | Out-Null
    [IO.File]::WriteAllText($old, (@{ vaults = @(@{ name = 'personal'; path = $vault2; scope = 'personal' }); promises = @(@{ id = 'legacy'; description = 'Old entry'; cadence = 'daily'; kept = @{ description = 'x' } }, @{ id = 'old-idea'; description = 'Old idea'; cadence = 'daily'; state = 'proposed'; kept = @{ description = 'x' } }, @{ id = 'cos-day-view'; description = 'Old day view'; cadence = 'daily'; dependsOn = @('legacy'); kept = @{ description = 'x' } }) } | ConvertTo-Json -Depth 8))
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Config $old migrate | Out-Null
    $m = [IO.File]::ReadAllText($old) | ConvertFrom-Json
    Check 'migrate renames proposed to suggested and cos-day-view to cos-morning-brief' (@($m.promises)[1].state -eq 'suggested' -and @($m.promises)[2].id -eq 'cos-morning-brief' -and @(@($m.promises)[2].dependsOn) -contains 'legacy')
    Check 'migrate gives an old config the Main channel and files its promises there' (@($m.channels)[0].id -eq 'main' -and @($m.promises)[0].channel -eq 'main' -and $m.board.enabled -eq $false)
    Check 'migrate brings an old config to the current schema' ($m.schemaVersion -eq 3 -and @($m.promises)[0].schemaVersion -eq 3 -and @($m.promises)[0].state -eq 'active' -and $m.bundles.'chief-of-staff'.enabled -eq $false)

    # ---- Groups, channels and tasks ----
    $r = Invoke-Pk group-add -Title 'Home life'
    Check 'group-add makes an id from the title' ($r.Code -eq 0 -and $r.Out -like '*home-life*')
    Check 'a group id is unique' ((Invoke-Pk group-add -Title 'Home life').Code -eq 1)
    $r = Invoke-Pk channel-add -Title 'House' -Group home-life -Topic 'Repairs and chores'
    Check 'channel-add files the channel in its group' ($r.Code -eq 0 -and $r.Out -like '*house*in group home-life*')
    Check 'a channel needs a known group' ((Invoke-Pk channel-add -Title 'Garden' -Group nope).Code -eq 1)
    [void](Invoke-Pk channel-add -Title 'Work stuff' -Id work)
    Check 'groups lists each group with its channels' ((Invoke-Pk groups).Out -like '*home-life*Home life*house*')
    Check 'channels lists Main and the new channels' ((Invoke-Pk channels).Out -like 'main*house*work*')
    Check 'the Main channel can''t be archived' ((Invoke-Pk channel-set -Id main -State archived).Code -eq 1)

    $r = Invoke-Pk task-add -Title 'Fix the gate sensor' -Channel house -Due 2026-12-31
    Check 'task-add numbers tasks and defaults to working' ($r.Code -eq 0 -and $r.Out -like 'Added task-1*working*house*')
    Check 'task-add refuses an unknown channel' ((Invoke-Pk task-add -Title 'x' -Channel nowhere).Code -eq 1)
    Check 'task-add refuses a bad due day' ((Invoke-Pk task-add -Title 'x' -Due tomorrow).Code -eq 1)
    [void](Invoke-Pk task-add -Title 'Pick a paint color')
    $r = Invoke-Pk task-set -Id 2 -State ready -Detail 'Which of the two greys?'
    Check 'task-set takes a bare number and moves the task to ready' ($r.Code -eq 0 -and $r.Out -like 'task-2 is ready*')
    $r = Invoke-Pk task-set -Id task-1 -State waiting -WaitingOn 'the installer'
    Check 'old state words still work (waiting is stopped)' ($r.Out -like 'task-1 is stopped*')
    $tj = (Invoke-Pk tasks -Format json).Out | ConvertFrom-Json
    $t1 = @($tj | Where-Object { $_.Id -eq 'task-1' })[0]
    $t2 = @($tj | Where-Object { $_.Id -eq 'task-2' })[0]
    Check 'tasks lists each task with its channel and state' ($t1.State -eq 'stopped' -and $t1.WaitingOn -eq 'the installer' -and $t1.ChannelTitle -eq 'House' -and $t2.Channel -eq 'main' -and $t2.Note -like '*greys*')
    $tmd = (Invoke-Pk tasks).Out
    Check 'the task list puts ready for you first' ($tmd -match '(?s)## Ready for you \(1\).*task-2.*## Stopped \(1\).*task-1')
    Check 'tasks filters by channel' (((Invoke-Pk tasks -Channel house -Format json).Out | ConvertFrom-Json | ForEach-Object { $_.Id }) -join ',' -eq 'task-1')
    Check 'a task''s changes are in the ledger' ((Get-Ledger) -match '\| task-ready \| task-2 \|' -and (Get-Ledger) -match '\| task-added \| task-1 \|')

    $ev = Write-Json 'ev.json' @{ id = 'log-closed-tasks'; description = 'Log each closed task in the daily note.'; cadence = 'event'; channel = 'house'; kept = @{ description = 'A Completed bullet names the task.' } }
    Check 'a promise can be filed in a channel' ((Invoke-Pk add -File $ev).Code -eq 0 -and (Invoke-Pk list).Out -like '*log-closed-tasks*channel house*')
    $evBad = Write-Json 'evbad.json' @{ id = 'nowhere-promise'; description = 'x'; cadence = 'on-demand'; channel = 'nowhere'; kept = @{ description = 'x' } }
    Check 'a promise must name a known channel' ((Invoke-Pk add -File $evBad).Code -eq 1)
    [void](Invoke-Pk task-set -Id 1 -Promise log-closed-tasks)
    $r = Invoke-Pk task-set -Id 1 -State resolved
    Check 'resolving a task that keeps an event promise makes the promise due' ($r.Out -like '*Due: log-closed-tasks*' -and (Get-Row 'log-closed-tasks').Status -eq 'due')
    $tj = (Invoke-Pk tasks -Format json).Out | ConvertFrom-Json
    Check 'a resolved task waits on no one' (@($tj | Where-Object { $_.Id -eq 'task-1' })[0].WaitingOn -eq '')
    $r = Invoke-Pk move -Id task-2 -Channel work
    Check 'move files a task in another channel' ($r.Code -eq 0 -and (((Invoke-Pk tasks -Channel work -Format json).Out | ConvertFrom-Json) | ForEach-Object { $_.Id }) -contains 'task-2')
    Check 'move files a promise in another channel' ((Invoke-Pk move -Id log-closed-tasks -Channel main).Code -eq 0 -and (Invoke-Pk list).Out -notlike '*channel house*')
    Check 'an archived channel takes no new tasks' ((Invoke-Pk channel-set -Id work -State archived).Code -eq 0 -and (Invoke-Pk task-add -Title 'x' -Channel work).Code -eq 1)
    [void](Invoke-Pk channel-set -Id work -State active)

    # ---- Board pages ----
    $boardDir = Join-Path $vault 'Promises\Board'
    New-Item -ItemType Directory -Path (Join-Path $boardDir 'Channels') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $boardDir 'Channels\work.md'), "# My own notes about work`n")
    $r = Invoke-Pk board
    Check 'board writes Home, Tasks and a page per channel' ($r.Code -eq 0 -and (Test-Path (Join-Path $boardDir 'Home.md')) -and (Test-Path (Join-Path $boardDir 'Tasks.md')) -and (Test-Path (Join-Path $boardDir 'Channels\house.md')) -and (Test-Path (Join-Path $boardDir 'Channels\main.md')))
    Check 'board never overwrites a page the user made' ($r.Out -like '*skipped: Promises/Board/Channels/work.md*' -and [IO.File]::ReadAllText((Join-Path $boardDir 'Channels\work.md')) -like '# My own notes*')
    $homePage = [IO.File]::ReadAllText((Join-Path $boardDir 'Home.md'))
    Check 'Home starts with what is ready for the user' ($homePage -like '*generated-by: promise-keeper*' -and $homePage -match '(?s)## Ready for you \(1\).*task-2.*Pick a paint color')
    Check 'Home lists channels under their group' ($homePage -match '(?s)## Channels.*Promises/Board/Channels/main\|Main.*## Home life.*Promises/Board/Channels/house\|House')
    $housePage = [IO.File]::ReadAllText((Join-Path $boardDir 'Channels\house.md'))
    Check 'a channel page shows its group and tasks' ($housePage -like '*Group: Home life*' -and $housePage -match '(?s)### Resolved.*task-1')
    [void](Invoke-Pk task-add -Title 'Call the roofer' -Channel house)
    Check 'the board is rebuilt after each change' ([IO.File]::ReadAllText((Join-Path $boardDir 'Channels\house.md')) -like '*Call the roofer*')
    Check 'board -Action disable stops the rebuilding' ((Invoke-Pk board -Action disable).Code -eq 0 -and (Invoke-Pk task-add -Title 'Quiet task').Out -notlike '*Board updated*')

    # ---- Local page (serve) ----
    # Raw HTTP, so the checks can send any Host or Origin header.
    function Invoke-Raw {
        param([string]$Method, [string]$Path, [hashtable]$Headers = @{}, [string]$Body = '', [string]$HostName = '')
        if (-not $HostName) { $HostName = "127.0.0.1:$port" }
        $c = New-Object System.Net.Sockets.TcpClient('127.0.0.1', $port)
        try {
            $s = $c.GetStream()
            $s.ReadTimeout = 15000
            $b = [Text.Encoding]::UTF8.GetBytes($Body)
            $req = "$Method $Path HTTP/1.1`r`nHost: $HostName`r`nContent-Length: $($b.Length)`r`nConnection: close`r`n"
            foreach ($k in $Headers.Keys) { $req += "${k}: $($Headers[$k])`r`n" }
            $h = [Text.Encoding]::ASCII.GetBytes($req + "`r`n")
            $s.Write($h, 0, $h.Length)
            $s.Write($b, 0, $b.Length)
            $s.Flush()
            $ms = New-Object IO.MemoryStream
            $buf = New-Object byte[] 8192
            while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
            $text = [Text.Encoding]::UTF8.GetString($ms.ToArray())
            $i = $text.IndexOf("`r`n`r`n")
            return [pscustomobject]@{ Code = [int](($text.Substring(0, $text.IndexOf("`r`n")) -split ' ')[1]); Head = $text.Substring(0, $i); Body = $text.Substring($i + 4) }
        } finally { $c.Close() }
    }
    $port = 18000 + (Get-Random -Maximum 2000)
    $srvOut = Join-Path $root 'serve-out.txt'
    $srvErr = Join-Path $root 'serve-err.txt'
    $srv = Start-Process powershell.exe -PassThru -NoNewWindow -RedirectStandardOutput $srvOut -RedirectStandardError $srvErr -ArgumentList @(
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$cli`"", '-Config', "`"$cfgPath`"", 'serve', '-Port', "$port", '-NoOpen')
    try {
        $key = ''
        for ($i = 0; $i -lt 150 -and -not $key; $i++) {
            Start-Sleep -Milliseconds 200
            try {
                $fs = [IO.File]::Open($srvOut, 'Open', 'Read', 'ReadWrite')
                $text = (New-Object IO.StreamReader($fs)).ReadToEnd()
                $fs.Close()
                $m = [regex]::Match($text, 'http://127\.0\.0\.1:' + $port + '/\?key=([0-9a-f]{48})')
                if ($m.Success) { $key = $m.Groups[1].Value }
            } catch { }
        }
        Check 'serve prints a loopback address with a fresh key' ([bool]$key)
        $auth = @{ 'X-PK-Token' = $key }
        $r = Invoke-Raw GET '/'
        Check 'serve gives the page, with a content policy' ($r.Code -eq 200 -and $r.Body -like '*<title>Promise Keeper</title>*' -and $r.Head -like "*Content-Security-Policy: default-src 'none'*")
        Check 'the API refuses a call without the key' ((Invoke-Raw GET '/api/state').Code -eq 401)
        Check 'the API refuses another host name (DNS rebinding)' ((Invoke-Raw GET '/api/state' $auth -HostName "evil.example:$port").Code -eq 403)
        Check 'the API refuses another site as origin' ((Invoke-Raw GET '/api/state' @{ 'X-PK-Token' = $key; 'Origin' = 'http://evil.example' }).Code -eq 403)
        $r = Invoke-Raw GET '/api/state' $auth
        $st = $r.Body | ConvertFrom-Json
        Check 'state lists channels and tasks from the promises file' ($r.Code -eq 200 -and (@($st.channels) | ForEach-Object { $_.id }) -contains 'house' -and (@($st.tasks) | ForEach-Object { $_.title }) -contains 'Call the roofer')
        $r = Invoke-Raw POST '/api/task-add' $auth '{"title":"Water the plants","channel":"house","state":"working","note":"Front porch"}'
        $newId = ''
        if (($r.Body | ConvertFrom-Json).message -match 'Added (task-\d+)') { $newId = $Matches[1] }
        $st = (Invoke-Raw GET '/api/state' $auth).Body | ConvertFrom-Json
        $t = @($st.tasks) | Where-Object { $_.id -eq $newId }
        Check 'the page adds a task through the engine' ($r.Code -eq 200 -and $t -and $t.state -eq 'working' -and $t.channel -eq 'house' -and (Get-Ledger) -match "\| task-added \| $newId \|")
        $r = Invoke-Raw POST '/api/task-set' $auth ('{"id":"' + $newId + '","state":"ready","note":"Which pots?"}')
        Check 'the page moves a task to ready for you' ($r.Code -eq 200 -and (((Invoke-Pk tasks -State ready -Format json).Out | ConvertFrom-Json) | Where-Object { $_.Id -eq $newId }).Note -eq 'Which pots?')
        $r = Invoke-Raw POST '/api/task-add' $auth '{"channel":"house"}'
        Check 'the page passes on the engine''s refusal' ($r.Code -eq 400 -and ($r.Body | ConvertFrom-Json).error -like '*needs a title*')
        $r = Invoke-Raw POST '/api/channel-add' $auth '{"title":"Garden"}'
        $r2 = Invoke-Raw POST '/api/move' $auth ('{"id":"' + $newId + '","channel":"garden"}')
        Check 'the page adds a channel and moves a task to it' ($r.Code -eq 200 -and $r2.Code -eq 200 -and (((Invoke-Pk tasks -Channel garden -Format json).Out | ConvertFrom-Json) | ForEach-Object { $_.Id }) -contains $newId)
        Check 'the page sees changes made by the command line' ((Invoke-Pk task-add -Title 'From a session').Code -eq 0 -and ((Invoke-Raw GET '/api/state' $auth).Body | ConvertFrom-Json).tasks.title -contains 'From a session')
        $r = Invoke-Raw POST '/api/stop' $auth
        Check 'Stop on the page ends the server' ($r.Code -eq 200 -and $srv.WaitForExit(15000))
        $busy = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $port)
        $busy.Start()
        try { $r = Invoke-Pk serve -Port $port -NoOpen } finally { $busy.Stop() }
        Check 'serve says when the port is in use' ($r.Code -eq 1 -and $r.Out -like "*Port $port is in use*")
    } finally {
        if ($srv -and -not $srv.HasExited) { Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue }
    }

    # ---- Discovery on an already set-up vault (no setup questions) ----
    $v3 = Join-Path $root 'Set Up Vault'
    foreach ($d in @('.obsidian', 'Journal\Daily', 'Templates', 'Tags\core\area', 'Tags\core\tool', 'Tags\ops-team\project', 'Tags\ops-team\project\nested', 'Tags\_local\project', 'Tools\repo-a', 'Tools\repo-b', 'Notes')) {
        New-Item -ItemType Directory -Path (Join-Path $v3 $d) -Force | Out-Null
    }
    function Write-Note([string]$Rel, [string]$Text) { [IO.File]::WriteAllText((Join-Path $v3 $Rel), $Text) }
    Write-Note '.obsidian\daily-notes.json' '{"folder":"Journal/Daily","format":"YYYY-MM-DD","template":"Templates/Daily"}'
    Write-Note '.obsidian\templates.json' '{"folder":"Templates"}'
    Write-Note 'Journal\Daily\2026-03-01.md' "# 2026-03-01`n"
    Write-Note 'Journal\Daily\2026-03-02.md' "# 2026-03-02`n"
    Write-Note 'Templates\Daily.md' "### Completed`n"
    Write-Note 'Tags\core\facets.md' "# Facets`n"
    Write-Note 'Tags\core\area\work.md' "---`ntag: area/work`nglossary_hash: aaa`n---`n"
    Write-Note 'Tags\core\tool\git.md' "---`ntag: tool/git`nglossary_hash: bbb`n---`n"
    Write-Note 'Tags\ops-team\project\pipeline.md' "---`ntag: project/pipeline`nglossary_hash: ccc`n---`n"
    Write-Note 'Tags\ops-team\project\nested\deep.md' "---`ntag: project/deep-one`nglossary_hash: ddd`n---`n"
    Write-Note 'Tags\_local\project\side.md' "---`ntag: project/side`nstatus: proposed`nowner: local`n---`n"
    Write-Note 'Tags\_local\project\dup.md' "---`ntag: area/work`nstatus: proposed`n---`n"
    Write-Note 'Tools\Code Projects Index.md' "# Code Projects`n"
    Write-Note 'Tools\repo-a\readme.md' "# a`n"
    Write-Note 'Tools\repo-b\readme.md' "# b`n"
    $fence = ([string][char]96) * 3
    Write-Note 'Notes\idea.md' ("---`ntags: [area/home]`n---`nA thought #technique/note-taking and a #2 not-a-tag`n" + $fence + "`n#code/not-a-tag`n" + $fence + "`n")
    $env:CLAUDE_PLUGIN_OPTION_PROPOSED_TAGS_FOLDER = 'Tags/_local'
    $env:CLAUDE_PLUGIN_OPTION_TOOLS_FOLDER = 'Tools'
    $disc = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $v3 discover -Format json | Out-String) | ConvertFrom-Json
    Check 'discover reads the daily notes folder from Obsidian''s settings' ($disc.dailyNotesFolder.value -eq 'Journal/Daily' -and $disc.dailyNotesFolder.source -eq 'obsidian-settings')
    Check 'discover finds the templates folder and the daily template' ($disc.templatesFolder.value -eq 'Templates' -and $disc.dailyNoteTemplate.value -eq 'Templates/Daily')
    Check 'discover finds the tags folder and the registry team' ($disc.tagsFolder.value -eq 'Tags' -and @($disc.registryTeams) -contains 'ops-team')
    Check 'discover keeps a tools setting that matches the vault' ($disc.toolsFolder.value -eq 'Tools')
    Check 'discover on a set-up vault leaves no gaps' (@($disc.gaps).Count -eq 0)
    $discMd = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $v3 discover | Out-String)
    Check 'discover names the setting that differs from the vault' ($discMd -like '*daily_notes_folder = Journal/Daily*' -and $discMd -like '*no setup questions*')
    $out3 = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $v3 init | Out-String)
    $c3 = [IO.File]::ReadAllText((Join-Path $v3 'Promises\promises.json')) | ConvertFrom-Json
    Check 'init uses the discovered daily notes folder' (@($c3.promises)[0].folder -eq 'Journal/Daily' -and $out3 -like '*from what is in the vault*')
    $empty = Join-Path $root 'Bare Vault'
    New-Item -ItemType Directory -Path (Join-Path $empty 'Notes') -Force | Out-Null
    $bare = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $empty discover -Format json | Out-String) | ConvertFrom-Json
    Check 'discover lists what a bare vault is missing' (@($bare.gaps) -contains 'dailyNotesFolder' -and @($bare.gaps) -contains 'tagsFolder')

    # ---- Tag index: every level, each tag once, with its source ----
    $tj = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $v3 tags -Format json | Out-String) | ConvertFrom-Json
    $names = @($tj | ForEach-Object { $_.tag })
    Check 'tags includes core tags' ($names -contains 'area/work' -and $names -contains 'tool/git')
    Check 'tags includes team tags, with the team as source' ((@($tj | Where-Object { $_.tag -eq 'project/pipeline' })[0].sources -contains 'team:ops-team'))
    Check 'tags walks deeper levels' ($names -contains 'project/deep-one')
    Check 'tags includes local proposed tags' ((@($tj | Where-Object { $_.tag -eq 'project/side' })[0].sources -contains 'local'))
    Check 'tags lists each tag once and merges sources' (@($tj | Where-Object { $_.tag -eq 'area/work' }).Count -eq 1 -and (@($tj | Where-Object { $_.tag -eq 'area/work' })[0].sources -contains 'core') -and (@($tj | Where-Object { $_.tag -eq 'area/work' })[0].sources -contains 'local'))
    Check 'a note without a tag key is not a tag' ($names -notcontains 'core/facets')
    Check 'tags leaves out tags only used in notes unless asked' ($names -notcontains 'technique/note-taking')
    $tn = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $v3 tags -IncludeNotes -Format json | Out-String) | ConvertFrom-Json
    $nn = @($tn | ForEach-Object { $_.tag })
    Check 'tags -IncludeNotes adds inline and frontmatter tags as used' ($nn -contains 'technique/note-taking' -and $nn -contains 'area/home')
    Check 'tags -IncludeNotes skips code blocks' ($nn -notcontains 'code/not-a-tag')
    $tmd = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cli -Vault $v3 tags | Out-String)
    Check 'tags prints counts by source' ($tmd -like '*core 2, team 2, local 1*')
    Remove-Item Env:\CLAUDE_PLUGIN_OPTION_PROPOSED_TAGS_FOLDER, Env:\CLAUDE_PLUGIN_OPTION_TOOLS_FOLDER -ErrorAction SilentlyContinue

    # ---- The ledger is append-only ----
    $lines = ((Get-Ledger) -split "`n") | Where-Object { $_ -match '^- \d{4}-' }
    Check 'every ledger line has time, event and id' (@($lines | Where-Object { $_ -notmatch '^- \S+ \| [a-z-]+ \| [a-z0-9-]+' }).Count -eq 0)
    Check 'the ledger keeps its earliest lines' ((Get-Ledger) -match '\| created \| daily-notes \|')
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item Env:\PROMISE_KEEPER_USER, Env:\PROMISE_KEEPER_NOW, Env:\CLAUDE_PLUGIN_OPTION_PROPOSED_TAGS_FOLDER, Env:\CLAUDE_PLUGIN_OPTION_TOOLS_FOLDER -ErrorAction SilentlyContinue
}

if ($failures -gt 0) { Write-Host "$failures check(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All promise checks passed'
exit 0
