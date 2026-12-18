<#
Promise Keeper command line. Every write the plugin makes for a promise goes through here,
so each one is checked, read back and recorded in the ledger.

  promises.ps1 [-Config <promises.json>] [-Vault <personal vault>] <command> [options]

Commands
  discover [-Format markdown|json]
                             Read the vault's layout (daily notes, templates, tags, repo pages) and
                             say what was found, which settings differ and what is missing. Read-only.
  init                       Write Promises/promises.json and the ledger in the personal vault. The
                             daily notes folder comes from -DailyNotesFolder, the plugin setting
                             when that folder exists, or what discover finds.
  tags [-IncludeNotes] [-Format markdown|json]
                             Every tag the vault knows, deduplicated, each with its source (core,
                             team:<name>, local, used): walks the whole tags folder recursively.
  list                       Every promise with its state.
  show -Id <id>              One promise, its terms and its history.
  add -File <entry.json>     Add a promise (validated: routing, definition of kept, dependencies).
  set-state -Id <id> -State <active|paused|archived|suggested> [-Reason <text>]
  renegotiate -Id <id> -File <changes.json> [-Reason <text>]
                             Change terms; the old terms stay in the promise's history.
  due -Id <id> [-Detail <text>]
                             An event-triggered promise is now due (a task closed, a decision made).
  keep -Id <id> -Note <path> [-VaultName <name>] [-SignedOffBy <name>]
                             Read back a note just written and record kept (with its hash) or missed.
  append -Id <id> -Note <path> -TextFile <file> [-VaultName <name>] [-SignedOffBy <name>]
                             Append text to a note (never overwrite), read it back, record the keep.
  miss -Id <id> -Detail <why>
                             Record a miss that the session noticed itself.
  verify [-Id <id>]          Check promises whose definition of kept names a path, and record the outcome.
  report [-Date yyyy-MM-dd] [-Format markdown|json|brief]
  bundle -Name <name> -Action <enable|disable|status>
  migrate                    Rewrite the config at the current schema version.

Groups, channels and tasks (organized the way Claude Duet does it)
  groups                     Every group and the channels filed in it.
  group-add -Title <title> [-Id <id>]
  group-set -Id <id> -Title <title>
  channels                   Every channel with its group, topic and counts. Main always exists.
  channel-add -Title <title> [-Id <id>] [-Group <id>] [-Topic <text>]
  channel-set -Id <id> [-Title <t>] [-Topic <t>] [-Group <id>|none] [-State active|archived]
  tasks [-Channel <id>] [-State <state>] [-Format markdown|json]
                             Tasks by state: ready (ready for you), working, stopped, resolved.
  task-add -Title <title> [-Channel <id>] [-Promise <id>] [-Due yyyy-MM-dd] [-Detail <note>]
           [-State <state>] [-WaitingOn <who>]
  task-set -Id <task-n|n> [-State <state>] [-Detail <note>] [-WaitingOn <who>|none]
           [-Due <day>|none] [-Promise <id>|none] [-Title <title>]
                             Resolving a task that keeps an event promise makes that promise due.
  move -Id <task or promise id> -Channel <id>
                             File a task or a promise in another channel.
  board [-Action enable|disable]
                             Write the board pages (Home, Tasks, one per channel) in the vault and
                             keep them rebuilt after each change. disable stops the rebuilding.
  serve [-Port <n>] [-NoOpen]
                             Open the board as a page in the browser: channels, tasks by state, add
                             and move. Listens on this computer only (127.0.0.1, default port 8765)
                             with a new key each run; runs until Stop on the page or Ctrl+C.

Exit codes: 0 done, 1 usage or config problem, 2 refused (routing, privacy or sign-off), 3 missed.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Command = 'report',
    [string]$Config = '',
    [string]$Vault = '',
    [string]$DailyNotesFolder = '',
    [string]$Id = '',
    [string]$File = '',
    [string]$State = '',
    [string]$Reason = '',
    [string]$Note = '',
    [string]$VaultName = '',
    [string]$TextFile = '',
    [string]$Detail = '',
    [string]$By = '',
    [string]$SignedOffBy = '',
    [string]$Date = '',
    [ValidateSet('markdown', 'json', 'brief')][string]$Format = 'markdown',
    [string]$Name = '',
    [string]$Action = '',
    [string]$Title = '',
    [string]$Channel = '',
    [string]$Group = '',
    [string]$Topic = '',
    [string]$Promise = '',
    [string]$Due = '',
    [string]$WaitingOn = '',
    [int]$Port = 8765,
    [switch]$NoOpen,
    [switch]$IncludeNotes
)

$ErrorActionPreference = 'Stop'
$pluginRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'promise-lib.ps1')
. (Join-Path (Join-Path (Join-Path $pluginRoot 'hooks') 'scripts') 'common.ps1')
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

function Stop-Usage([string]$Message) {
    [Console]::Error.WriteLine($Message)
    exit 1
}

function Resolve-ConfigPath {
    if ($Config) { return [Environment]::ExpandEnvironmentVariables($Config) }
    $opt = Get-PluginOption -Key 'promises_file'
    if ($opt) { return [Environment]::ExpandEnvironmentVariables($opt) }
    $root = $Vault
    if (-not $root) { $root = Get-VaultRoot }
    if (-not $root) { Stop-Usage 'No vault: pass -Vault <folder> or -Config <promises.json>, or set the plugin''s vault_path.' }
    return (Get-PkDefaultConfigPath ([Environment]::ExpandEnvironmentVariables($root)))
}

function Write-Result($Result) {
    switch ($Result.Result) {
        'kept' { Write-Output "Kept: $Id, $($Result.Note) (sha $($Result.Sha))."; Update-Board $cfg; exit 0 }
        'missed' { Write-Output "Missed: $Id. $($Result.Reason). The miss is in the ledger, and the next session will raise it."; Update-Board $cfg; exit 3 }
        'refused' { Write-Output "Refused: $($Result.Reason)"; exit 2 }
    }
}

function Update-Board($Cfg) {
    # Rebuilds the board pages after a change, once the user has turned the board on.
    if ($Cfg.board.enabled -ne $true) { return }
    $res = Write-PkBoard $Cfg ''
    $skipped = @($res | Where-Object { $_.Result -eq 'skipped' } | ForEach-Object { $_.Page })
    if ($skipped.Count -gt 0) { Write-Output "Board updated, except pages you made yourself, which were left alone: $($skipped -join ', ')." }
    else { Write-Output 'Board updated.' }
}

function Read-JsonFile([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { Stop-Usage "No file at '$Path'." }
    return (ConvertTo-PkHashtable ([System.IO.File]::ReadAllText($Path, (New-Object System.Text.UTF8Encoding($false))) | ConvertFrom-Json))
}

function Resolve-VaultForScan {
    $root = $Vault
    if (-not $root) { $root = Get-VaultRoot }
    if (-not $root -and $Config) { $root = Split-Path -Parent (Split-Path -Parent ([Environment]::ExpandEnvironmentVariables($Config))) }
    if (-not $root) { Stop-Usage 'No vault: pass -Vault <folder>, or set the plugin''s vault_path.' }
    $root = [Environment]::ExpandEnvironmentVariables($root)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { Stop-Usage "No folder at '$root'." }
    return (Resolve-Path -LiteralPath $root).ProviderPath.TrimEnd('\', '/')
}

# Settings as the user set them ('' when unset), for comparing with what the vault has.
$setDaily = Get-PluginOption -Key 'daily_notes_folder'
$setProposed = Get-PluginOption -Key 'proposed_tags_folder' -Default 'Tags/_local'
$setTools = Get-PluginOption -Key 'tools_folder' -Default '30-Resources/Tools'

try {
    if ($Command -eq 'discover') {
        $root = Resolve-VaultForScan
        $schema = Find-PkVaultSchema $root $setDaily $setProposed $setTools
        if ($Format -eq 'json') { Write-Output ($schema | ConvertTo-Json -Depth 6) }
        else { foreach ($l in (Format-PkVaultSchema $schema $setDaily $setProposed $setTools)) { Write-Output $l } }
        exit 0
    }
    if ($Command -eq 'tags') {
        $root = Resolve-VaultForScan
        $tags = Get-PkTagIndex -Vault $root -ProposedFolder $setProposed -IncludeNotes:$IncludeNotes
        if ($Format -eq 'json') { Write-Output (ConvertTo-Json -InputObject @($tags) -Depth 5) }
        else {
            $c = Get-PkTagCounts $tags
            Write-Output "$($c.total) tags: core $($c.core), team $($c.team), local $($c.local), used in notes without a page $($c.used)."
            Write-Output ''
            foreach ($l in (Format-PkTagIndex $tags)) { Write-Output $l }
        }
        exit 0
    }
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}

$configPath = Resolve-ConfigPath

try {
    if ($Command -eq 'init') {
        if (Test-Path -LiteralPath $configPath -PathType Leaf) { Write-Output "Already set up: $configPath"; exit 0 }
        $root = $Vault
        if (-not $root) { $root = Get-VaultRoot }
        if (-not $root) { $root = Split-Path -Parent (Split-Path -Parent $configPath) }
        $folder = $DailyNotesFolder
        $from = 'the -DailyNotesFolder you gave'
        if (-not $folder -and $setDaily -and (Test-Path -LiteralPath (Resolve-VaultFolder -Vault $root -Folder $setDaily) -PathType Container)) { $folder = $setDaily; $from = 'the daily_notes_folder setting' }
        if (-not $folder -and (Test-Path -LiteralPath $root -PathType Container)) {
            $found = (Find-PkVaultSchema $root $setDaily $setProposed $setTools).dailyNotesFolder
            if ($found.source -ne 'missing' -and $found.value) { $folder = $found.value; $from = "what is in the vault ($($found.evidence))" }
        }
        if (-not $folder) { $folder = 'Daily Notes'; $from = 'the default, since the vault has no daily notes yet' }
        $cfg = New-PkConfig -PersonalVault $root -DailyFolder $folder
        Save-PkConfig $cfg $configPath
        [void](Add-PkLedgerLine $cfg 'created' 'daily-notes' @{ by = (Get-PkUser $By); detail = 'state active (init)' })
        Write-Output "Set up: $configPath, with one active promise (daily-notes) and the ledger at $($cfg.ledger). Daily notes folder: $folder, from $from."
        exit 0
    }

    $cfg = Read-PkConfig $configPath

    switch ($Command) {
        'list' {
            foreach ($p in (Get-PkList $cfg.promises)) {
                $b = if ([string]$p.bundle) { " [bundle $($p.bundle)]" } else { '' }
                if ([string]$p.channel -and [string]$p.channel -ne 'main') { $b += " [channel $($p.channel)]" }
                Write-Output ("{0,-24} {1,-9} {2,-10} {3}{4}" -f $p.id, $p.state, $p.cadence, $p.description, $b)
            }
        }
        'show' {
            $p = Get-PkPromise $cfg $Id
            if (-not $p) { Stop-Usage "No promise with id '$Id'." }
            Write-Output ($p | ConvertTo-Json -Depth 12)
        }
        'add' {
            $p = Add-PkPromise $cfg (Read-JsonFile $File) $By
            Save-PkConfig $cfg $configPath
            Write-Output "Added: $($p.id) ($($p.state))."
            Update-Board $cfg
        }
        'set-state' {
            $p = Set-PkState $cfg $Id $State $By $Reason
            Save-PkConfig $cfg $configPath
            Write-Output "$($p.id) is now $($p.state)."
            Update-Board $cfg
        }
        'renegotiate' {
            $p = Update-PkTerms $cfg $Id (Read-JsonFile $File) $By $Reason
            Save-PkConfig $cfg $configPath
            Write-Output "Renegotiated: $($p.id). The old terms are in its history."
        }
        'due' {
            $p = Get-PkPromise $cfg $Id
            if (-not $p) { Stop-Usage "No promise with id '$Id'." }
            if ([string]$p.state -ne 'active') { Write-Output "$Id is $($p.state); nothing is due."; exit 0 }
            [void](Add-PkLedgerLine $cfg 'due' $Id @{ by = (Get-PkUser $By); detail = $Detail })
            Write-Output "Due: $Id. Keep it this session, then record the keep."
        }
        'keep' {
            if (-not $Note) { Stop-Usage 'keep needs -Note <vault-relative path>.' }
            Write-Result (Invoke-PkKeep $cfg $Id $VaultName $Note $By $SignedOffBy)
        }
        'append' {
            if (-not $Note -or -not $TextFile) { Stop-Usage 'append needs -Note and -TextFile.' }
            $text = [System.IO.File]::ReadAllText($TextFile, (New-Object System.Text.UTF8Encoding($false)))
            Write-Result (Invoke-PkAppend $cfg $Id $VaultName $Note $text $By $SignedOffBy)
        }
        'miss' {
            if (-not (Get-PkPromise $cfg $Id)) { Stop-Usage "No promise with id '$Id'." }
            [void](Add-PkLedgerLine $cfg 'missed' $Id @{ by = (Get-PkUser $By); detail = $Detail })
            Write-Output "Recorded the miss for $Id."
            exit 3
        }
        'verify' {
            $ids = if ($Id) { @($Id) } else {
                @((Get-PkList $cfg.promises) | Where-Object {
                        [string]$_.state -eq 'active' -and ([string]$_.cadence -eq 'daily' -or [string]$_.cadence -eq 'weekly') -and
                        $_.kept -and $_.kept.Contains('check') -and $_.kept.check -and $_.kept.check.Contains('path') -and [string]$_.kept.check.path -and -not ([string]$_.kept.check.path).Contains('*') } | ForEach-Object { [string]$_.id })
            }
            $anyMiss = $false
            foreach ($i in $ids) {
                foreach ($r in (Invoke-PkVerify $cfg $i $By)) {
                    if ($r.Result -eq 'kept') { Write-Output "Kept: $i in $($r.Vault) (sha $($r.Sha))." }
                    else { Write-Output "Missed: $i in $($r.Vault): $($r.Reason)."; $anyMiss = $true }
                }
            }
            if ($anyMiss) { exit 3 }
        }
        'report' {
            $day = if ($Date) { $Date } else { (Get-PkNow).DateTime.ToString('yyyy-MM-dd') }
            $rows = Get-PkReport $cfg $day
            switch ($Format) {
                'json' { Write-Output (ConvertTo-Json -InputObject @($rows) -Depth 6) }
                'brief' { foreach ($l in (Format-PkBrief $rows)) { Write-Output $l } }
                default { Write-Output (Format-PkReport $rows $day) }
            }
        }
        'bundle' {
            if (-not $Name) { Stop-Usage 'bundle needs -Name.' }
            switch ($Action) {
                'enable' { $r = Set-PkBundle $cfg $pluginRoot $Name $true $By; Save-PkConfig $cfg $configPath; Write-Output "Bundle $Name is on. Added: $(@($r.Added) -join ', '). Resumed: $(@($r.Changed) -join ', ')." }
                'disable' { $r = Set-PkBundle $cfg $pluginRoot $Name $false $By; Save-PkConfig $cfg $configPath; Write-Output "Bundle $Name is off. Paused: $(@($r.Changed) -join ', '). Its history stays in the ledger." }
                'status' { if (Test-PkBundleEnabled $cfg $Name) { Write-Output "$Name is on." } else { Write-Output "$Name is off." } }
                default { Stop-Usage 'bundle -Action must be enable, disable or status.' }
            }
        }
        'groups' {
            $groups = @(Get-PkList $cfg.groups)
            if ($groups.Count -eq 0) { Write-Output 'No groups yet. Add one with group-add -Title <title>.' }
            foreach ($g in $groups) {
                $members = @((Get-PkList $cfg.channels) | Where-Object { [string]$_.group -eq [string]$g.id } | ForEach-Object { [string]$_.id })
                Write-Output ("{0,-24} {1} ({2})" -f $g.id, $g.title, $(if ($members.Count -gt 0) { $members -join ', ' } else { 'no channels' }))
            }
        }
        'group-add' {
            $g = Add-PkGroup $cfg $Id $Title $By
            Save-PkConfig $cfg $configPath
            Write-Output "Added group: $($g.id) ($($g.title))."
            Update-Board $cfg
        }
        'group-set' {
            $g = Set-PkGroup $cfg $Id $Title $By
            Save-PkConfig $cfg $configPath
            Write-Output "Group $($g.id) is now called $($g.title)."
            Update-Board $cfg
        }
        'channels' {
            $day = (Get-PkNow).DateTime.ToString('yyyy-MM-dd')
            $rows = Get-PkReport $cfg $day
            $taskRows = Get-PkTaskRows -Config $cfg -ReportRows $rows -Today ([datetime]::ParseExact($day, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture))
            $out = @()
            foreach ($c in (Get-PkList $cfg.channels)) {
                $n = Get-PkChannelCounts $cfg ([string]$c.id) $rows $taskRows
                $out += [pscustomobject]@{ Id = [string]$c.id; Title = [string]$c.title; Group = [string]$c.group; Topic = [string]$c.topic; State = [string]$c.state; Promises = $n.Promises; Missed = $n.Missed; OpenTasks = $n.Open; Ready = $n.Ready }
            }
            if ($Format -eq 'json') { Write-Output (ConvertTo-Json -InputObject @($out) -Depth 4) }
            else {
                foreach ($o in $out) {
                    $grp = if ($o.Group) { "group $($o.Group)" } else { 'no group' }
                    $st = if ($o.State -eq 'archived') { ', archived' } else { '' }
                    Write-Output ("{0,-24} {1} ({2}{3}): {4} promises, {5} missed, {6} open tasks, {7} ready for you" -f $o.Id, $o.Title, $grp, $st, $o.Promises, $o.Missed, $o.OpenTasks, $o.Ready)
                }
            }
        }
        'channel-add' {
            $c = Add-PkChannel $cfg $Id $Title $Group $Topic $By
            Save-PkConfig $cfg $configPath
            Write-Output "Added channel: $($c.id) ($($c.title))$(if ($c.group) { ' in group ' + $c.group })."
            Update-Board $cfg
        }
        'channel-set' {
            $c = Set-PkChannel $cfg $Id $Title $Group $Topic $State $By
            Save-PkConfig $cfg $configPath
            Write-Output "Channel $($c.id): $($c.title), $($c.state)$(if ($c.group) { ', group ' + $c.group })."
            Update-Board $cfg
        }
        'tasks' {
            $day = (Get-PkNow).DateTime.ToString('yyyy-MM-dd')
            $rows = Get-PkReport $cfg $day
            $taskRows = Get-PkTaskRows -Config $cfg -ReportRows $rows -Channel $Channel -State $State -Today ([datetime]::ParseExact($day, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture))
            if ($Format -eq 'json') { Write-Output (ConvertTo-Json -InputObject @($taskRows) -Depth 4) }
            else { foreach ($l in (Format-PkTaskList $taskRows -ShowChannel:(-not $Channel))) { Write-Output $l } }
        }
        'task-add' {
            $t = Add-PkTask $cfg $Title $Channel $Promise $Due $Detail $State $WaitingOn $By
            Save-PkConfig $cfg $configPath
            Write-Output "Added $($t.id): $($t.title) ($($t.state), channel $($t.channel)$(if ($t.promise) { ', keeps ' + $t.promise }))."
            Update-Board $cfg
        }
        'task-set' {
            $r = Set-PkTask $cfg $Id $State $Detail $WaitingOn $Due $Promise $Title $By
            Save-PkConfig $cfg $configPath
            Write-Output "$($r.Task.id) is $($r.Task.state)."
            if ($r.MadeDue) { Write-Output "Due: $($r.MadeDue), because this task kept it. Keep it this session (log the closed task), then record the keep." }
            Update-Board $cfg
        }
        'move' {
            $r = Move-PkItem $cfg $Id $Channel $By
            Save-PkConfig $cfg $configPath
            Write-Output "Moved $($r.Kind) $($r.Id) from $($r.From) to $($r.To)."
            Update-Board $cfg
        }
        'board' {
            if ($Action -eq 'disable') {
                $cfg.board.enabled = $false
                Save-PkConfig $cfg $configPath
                Write-Output 'The board pages stay as they are and are no longer rebuilt.'
                exit 0
            }
            if ($Action -and $Action -ne 'enable') { Stop-Usage 'board -Action must be enable or disable.' }
            $cfg.board.enabled = $true
            Save-PkConfig $cfg $configPath
            $res = Write-PkBoard $cfg $Date
            foreach ($x in $res) { Write-Output ("{0}: {1}" -f $x.Result, $x.Page) }
            Write-Output "Board: [[$(([string]$cfg.board.folder).Trim('/'))/Home]]. It is rebuilt after each change to groups, channels or tasks."
        }
        'serve' {
            . (Join-Path $PSScriptRoot 'web-lib.ps1')
            Start-PkWebServer -ConfigPath $configPath -Port $Port -NoOpen:$NoOpen -PageFile (Join-Path (Join-Path $pluginRoot 'web') 'board.html')
        }
        'migrate' {
            Save-PkConfig $cfg $configPath
            Write-Output "The config is at schema version $($cfg.schemaVersion)."
        }
        default { Stop-Usage "Unknown command '$Command'. Run Get-Help on this script for the list." }
    }
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
