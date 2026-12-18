# Promise Keeper workspace: groups, channels and tasks, organized the way Claude Duet does it,
# and the board pages that show them in the vault (Home, one page per channel, Tasks).
# Dot-sourced by promise-lib.ps1, which it relies on (Get-PkList, Get-PkNow, the ledger).
# Windows PowerShell 5.1 compatible. Keep this file ASCII-only.
#
# A group files related channels together. A channel is a lasting subject (a project, a team,
# home) with its own promises and tasks; the Main channel holds everything not filed elsewhere.
# A task is one piece of work, in one of four states: working (Claude is on it), ready (ready
# for you: something for the user to look at or answer), stopped (blocked, or waiting on
# someone else) and resolved (closed). A task can name the promise it keeps.

$script:PkTaskStates = @('working', 'ready', 'stopped', 'resolved')
$script:PkTaskStateAliases = @{ 'ready-for-you' = 'ready'; waiting = 'stopped'; blocked = 'stopped'; done = 'resolved'; closed = 'resolved' }
$script:PkTaskLabels = [ordered]@{ ready = 'Ready for you'; working = 'Working'; stopped = 'Stopped'; resolved = 'Resolved' }
$script:PkMainChannel = 'main'
$script:PkBoardMarker = 'generated-by: promise-keeper'
$script:PkResolvedDays = 14

# ---- Defaults and lookups -----------------------------------------------------

function New-PkMainChannel {
    return [ordered]@{ id = $script:PkMainChannel; title = 'Main'; group = ''; topic = 'Everything not filed in another channel.'; state = 'active'; createdAt = '' }
}

function Set-PkWorkspaceDefaults {
    # Fills the workspace parts a config may lack (schema 2 and earlier had none) and makes
    # sure the Main channel exists.
    param($Config)
    foreach ($k in @('groups', 'channels', 'tasks')) {
        if (-not $Config.Contains($k) -or $null -eq $Config[$k]) { $Config[$k] = @() }
    }
    if (-not $Config.Contains('board') -or $null -eq $Config.board) { $Config.board = [ordered]@{} }
    if (-not $Config.board.Contains('folder') -or -not [string]$Config.board.folder) { $Config.board.folder = 'Promises/Board' }
    if (-not $Config.board.Contains('enabled')) { $Config.board.enabled = $false }
    $hasMain = $false
    foreach ($c in (Get-PkList $Config.channels)) {
        if ([string]$c.id -eq $script:PkMainChannel) { $hasMain = $true }
        foreach ($k in @('title', 'group', 'topic', 'createdAt')) { if (-not $c.Contains($k)) { $c[$k] = '' } }
        if (-not $c.Contains('state') -or -not [string]$c.state) { $c.state = 'active' }
        if (-not [string]$c.title) { $c.title = [string]$c.id }
    }
    if (-not $hasMain) {
        $list = New-Object System.Collections.ArrayList
        [void]$list.Add((New-PkMainChannel))
        foreach ($c in (Get-PkList $Config.channels)) { [void]$list.Add($c) }
        $Config.channels = $list
    }
    foreach ($t in (Get-PkList $Config.tasks)) {
        foreach ($k in @('title', 'promise', 'due', 'waitingOn', 'note', 'createdAt', 'updatedAt')) { if (-not $t.Contains($k)) { $t[$k] = '' } }
        if (-not $t.Contains('channel') -or -not [string]$t.channel) { $t.channel = $script:PkMainChannel }
        if (-not $t.Contains('state') -or -not [string]$t.state) { $t.state = 'working' }
        $t.state = Resolve-PkTaskState ([string]$t.state)
        if (-not $t.Contains('history')) { $t.history = @() }
    }
}

function Resolve-PkTaskState {
    param([string]$State)
    $s = ([string]$State).ToLowerInvariant().Trim()
    if ($s -and $script:PkTaskStateAliases.ContainsKey($s)) { return $script:PkTaskStateAliases[$s] }
    return $s
}

function Resolve-PkTaskId {
    # Accepts task-3 or a bare 3.
    param([string]$Id)
    $i = ([string]$Id).Trim().ToLowerInvariant()
    if ($i -match '^\d+$') { return "task-$i" }
    return $i
}

function ConvertTo-PkSlug {
    param([string]$Text)
    $s = ([string]$Text).ToLowerInvariant() -replace '[^a-z0-9]+', '-'
    $s = $s.Trim('-')
    if ($s.Length -gt 64) { $s = $s.Substring(0, 64).Trim('-') }
    return $s
}

function Test-PkWorkspaceId {
    param([string]$Id)
    return ([string]$Id -match '^[a-z0-9][a-z0-9-]{0,63}$')
}

function Get-PkGroup {
    param($Config, [string]$Id)
    foreach ($g in (Get-PkList $Config.groups)) { if ([string]$g.id -eq $Id) { return $g } }
    return $null
}

function Get-PkChannel {
    param($Config, [string]$Id)
    if (-not $Id) { $Id = $script:PkMainChannel }
    foreach ($c in (Get-PkList $Config.channels)) { if ([string]$c.id -eq $Id) { return $c } }
    return $null
}

function Get-PkTask {
    param($Config, [string]$Id)
    $Id = Resolve-PkTaskId $Id
    foreach ($t in (Get-PkList $Config.tasks)) { if ([string]$t.id -eq $Id) { return $t } }
    return $null
}

function Add-PkListItem {
    # Returns a new list with the item appended, so the config's array can be replaced whole.
    param($Value, $Item)
    $list = New-Object System.Collections.ArrayList
    foreach ($x in (Get-PkList $Value)) { [void]$list.Add($x) }
    [void]$list.Add($Item)
    return , $list
}

function Add-PkItemHistory {
    param($Item, [string]$Change, [string]$By, [string]$Note)
    $h = [ordered]@{ at = (Format-PkTime (Get-PkNow)); by = (Get-PkUser $By); change = $Change }
    if ($Item.Contains('state')) { $h.state = [string]$Item.state }
    if ($Note) { $h.note = $Note }
    $Item.history = Add-PkListItem $Item.history $h
}

# ---- Groups and channels --------------------------------------------------------

function Add-PkGroup {
    param($Config, [string]$Id, [string]$Title, [string]$By)
    if (-not $Title) { throw 'A group needs a title (-Title).' }
    if (-not $Id) { $Id = ConvertTo-PkSlug $Title }
    if (-not (Test-PkWorkspaceId $Id)) { throw "Group id '$Id' must be kebab-case (a-z, 0-9, -)." }
    if (Get-PkGroup $Config $Id) { throw "A group with id '$Id' already exists." }
    $g = [ordered]@{ id = $Id; title = $Title; createdAt = (Format-PkTime (Get-PkNow)) }
    $Config.groups = Add-PkListItem $Config.groups $g
    [void](Add-PkLedgerLine $Config 'group-added' $Id @{ by = (Get-PkUser $By); detail = $Title })
    return $g
}

function Set-PkGroup {
    param($Config, [string]$Id, [string]$Title, [string]$By)
    $g = Get-PkGroup $Config $Id
    if (-not $g) { throw "No group with id '$Id'." }
    if (-not $Title) { throw 'Nothing to change: give -Title.' }
    $g.title = $Title
    [void](Add-PkLedgerLine $Config 'group-renamed' $Id @{ by = (Get-PkUser $By); detail = $Title })
    return $g
}

function Add-PkChannel {
    param($Config, [string]$Id, [string]$Title, [string]$Group, [string]$Topic, [string]$By)
    if (-not $Title) { throw 'A channel needs a title (-Title).' }
    if (-not $Id) { $Id = ConvertTo-PkSlug $Title }
    if (-not (Test-PkWorkspaceId $Id)) { throw "Channel id '$Id' must be kebab-case (a-z, 0-9, -)." }
    if (Get-PkChannel $Config $Id) { throw "A channel with id '$Id' already exists." }
    if ($Group -and -not (Get-PkGroup $Config $Group)) { throw "No group with id '$Group'. Add it first with group-add." }
    $c = [ordered]@{ id = $Id; title = $Title; group = [string]$Group; topic = [string]$Topic; state = 'active'; createdAt = (Format-PkTime (Get-PkNow)) }
    $Config.channels = Add-PkListItem $Config.channels $c
    [void](Add-PkLedgerLine $Config 'channel-added' $Id @{ by = (Get-PkUser $By); detail = $Title })
    return $c
}

function Set-PkChannel {
    # Changes a channel's title, topic or group, or archives or reopens it. -Group none takes
    # it out of its group. The Main channel can't be archived or put in a group.
    param($Config, [string]$Id, [string]$Title, [string]$Group, [string]$Topic, [string]$State, [string]$By)
    $c = Get-PkChannel $Config $Id
    if (-not $c) { throw "No channel with id '$Id'." }
    $changed = @()
    if ($Title) { $c.title = $Title; $changed += 'title' }
    if ($Topic) { $c.topic = $Topic; $changed += 'topic' }
    if ($Group) {
        if ($Id -eq $script:PkMainChannel) { throw 'The Main channel is not filed in a group.' }
        if ($Group -eq 'none') { $c.group = '' }
        elseif (-not (Get-PkGroup $Config $Group)) { throw "No group with id '$Group'." }
        else { $c.group = $Group }
        $changed += 'group'
    }
    if ($State) {
        $s = $State.ToLowerInvariant()
        if ($s -ne 'active' -and $s -ne 'archived') { throw 'A channel''s state is active or archived.' }
        if ($Id -eq $script:PkMainChannel -and $s -eq 'archived') { throw 'The Main channel can''t be archived.' }
        $c.state = $s
        $changed += 'state'
    }
    if ($changed.Count -eq 0) { throw 'Nothing to change: give -Title, -Topic, -Group or -State.' }
    [void](Add-PkLedgerLine $Config 'channel-changed' $Id @{ by = (Get-PkUser $By); detail = ('changed ' + ($changed -join ', ')) })
    return $c
}

# ---- Tasks ---------------------------------------------------------------------------

function Test-PkDay {
    param([string]$Day)
    $d = [datetime]::MinValue
    return [datetime]::TryParseExact($Day, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)
}

function Add-PkTask {
    param($Config, [string]$Title, [string]$Channel, [string]$Promise, [string]$Due, [string]$Note, [string]$State, [string]$WaitingOn, [string]$By)
    if (-not $Title) { throw 'A task needs a title (-Title).' }
    if (-not $Channel) { $Channel = $script:PkMainChannel }
    $c = Get-PkChannel $Config $Channel
    if (-not $c) { throw "No channel with id '$Channel'." }
    if ([string]$c.state -eq 'archived') { throw "The channel '$Channel' is archived. Reopen it or pick another." }
    if ($Promise) {
        $p = Get-PkPromise $Config $Promise
        if (-not $p) { throw "No promise with id '$Promise'." }
        $Promise = [string]$p.id
    }
    if ($Due -and -not (Test-PkDay $Due)) { throw "Due must be a date like 2026-12-31, not '$Due'." }
    if (-not $State) { $State = 'working' }
    $State = Resolve-PkTaskState $State
    if ($script:PkTaskStates -notcontains $State) { throw "A task's state is one of: $($script:PkTaskStates -join ', ')." }
    $n = 0
    foreach ($t in (Get-PkList $Config.tasks)) {
        if ([string]$t.id -match '^task-(\d+)$') { $v = [int]$Matches[1]; if ($v -gt $n) { $n = $v } }
    }
    $now = Format-PkTime (Get-PkNow)
    $task = [ordered]@{
        id        = 'task-' + ($n + 1)
        title     = $Title
        channel   = $Channel
        state     = $State
        promise   = [string]$Promise
        due       = [string]$Due
        waitingOn = [string]$WaitingOn
        note      = [string]$Note
        createdAt = $now
        updatedAt = $now
        history   = @()
    }
    Add-PkItemHistory $task 'created' $By $Note
    $Config.tasks = Add-PkListItem $Config.tasks $task
    [void](Add-PkLedgerLine $Config 'task-added' $task.id @{ by = (Get-PkUser $By); detail = "$State in $Channel; $Title" })
    return $task
}

function Set-PkTask {
    # Moves a task to a new state, or changes its note, due day, promise or who it waits on.
    # Resolving a task that keeps an event promise makes that promise due, so the session
    # keeps it (logs the closed task) and records the keep.
    param($Config, [string]$Id, [string]$State, [string]$Note, [string]$WaitingOn, [string]$Due, [string]$Promise, [string]$Title, [string]$By)
    $t = Get-PkTask $Config $Id
    if (-not $t) { throw "No task with id '$Id'." }
    $changed = @()
    $old = [string]$t.state
    if ($State) {
        $s = Resolve-PkTaskState $State
        if ($script:PkTaskStates -notcontains $s) { throw "A task's state is one of: $($script:PkTaskStates -join ', ')." }
        $t.state = $s
        $changed += 'state'
    }
    if ($Title) { $t.title = $Title; $changed += 'title' }
    if ($Note) { $t.note = $Note; $changed += 'note' }
    if ($WaitingOn) { if ($WaitingOn -eq 'none') { $t.waitingOn = '' } else { $t.waitingOn = $WaitingOn }; $changed += 'waitingOn' }
    if ($Due) {
        if ($Due -eq 'none') { $t.due = '' }
        elseif (-not (Test-PkDay $Due)) { throw "Due must be a date like 2026-12-31, not '$Due'." }
        else { $t.due = $Due }
        $changed += 'due'
    }
    if ($Promise) {
        if ($Promise -eq 'none') { $t.promise = '' }
        else {
            $p = Get-PkPromise $Config $Promise
            if (-not $p) { throw "No promise with id '$Promise'." }
            $t.promise = [string]$p.id
        }
        $changed += 'promise'
    }
    if ($changed.Count -eq 0) { throw 'Nothing to change: give -State, -Detail, -WaitingOn, -Due, -Promise or -Title.' }
    # A task that is no longer stopped waits on no one.
    if ([string]$t.state -ne 'stopped' -and -not $WaitingOn) { $t.waitingOn = '' }
    $t.updatedAt = Format-PkTime (Get-PkNow)
    $change = if ($changed -contains 'state' -and $old -ne [string]$t.state) { [string]$t.state } else { 'changed' }
    Add-PkItemHistory $t $change $By $Note
    $detail = @("was $old")
    if ($Note) { $detail += $Note }
    [void](Add-PkLedgerLine $Config ('task-' + $change) ([string]$t.id) @{ by = (Get-PkUser $By); detail = ($detail -join '; ') })
    $madeDue = ''
    if ([string]$t.state -eq 'resolved' -and $old -ne 'resolved' -and [string]$t.promise) {
        $p = Get-PkPromise $Config ([string]$t.promise)
        if ($p -and [string]$p.state -eq 'active' -and [string]$p.cadence -eq 'event') {
            [void](Add-PkLedgerLine $Config 'due' ([string]$p.id) @{ by = (Get-PkUser $By); detail = "$($t.id) resolved: $($t.title)" })
            $madeDue = [string]$p.id
        }
    }
    return [pscustomobject]@{ Task = $t; MadeDue = $madeDue }
}

function Move-PkItem {
    # Files a task or a promise in another channel.
    param($Config, [string]$Id, [string]$Channel, [string]$By)
    if (-not $Channel) { throw 'move needs -Channel (main for the Main channel).' }
    $c = Get-PkChannel $Config $Channel
    if (-not $c) { throw "No channel with id '$Channel'." }
    if ([string]$c.state -eq 'archived') { throw "The channel '$Channel' is archived." }
    $t = Get-PkTask $Config $Id
    if ($t) {
        $from = [string]$t.channel
        $t.channel = $Channel
        $t.updatedAt = Format-PkTime (Get-PkNow)
        Add-PkItemHistory $t 'moved' $By "from $from to $Channel"
        [void](Add-PkLedgerLine $Config 'moved' ([string]$t.id) @{ by = (Get-PkUser $By); detail = "from $from to $Channel" })
        return [pscustomobject]@{ Kind = 'task'; Id = [string]$t.id; From = $from; To = $Channel }
    }
    $p = Get-PkPromise $Config $Id
    if ($p) {
        $from = [string]$p.channel
        $p.channel = $Channel
        Add-PkHistory $p 'moved' $By "from $from to $Channel" $null
        [void](Add-PkLedgerLine $Config 'moved' ([string]$p.id) @{ by = (Get-PkUser $By); detail = "from $from to $Channel" })
        return [pscustomobject]@{ Kind = 'promise'; Id = [string]$p.id; From = $from; To = $Channel }
    }
    throw "No task or promise with id '$Id'."
}

function Get-PkTaskRows {
    # Tasks as flat objects for listing and JSON, with the kept status of the promise each keeps.
    param($Config, $ReportRows, [string]$Channel, [string]$State, [datetime]$Today, [switch]$AllResolved)
    $rows = @()
    foreach ($t in (Get-PkList $Config.tasks)) {
        if ($Channel -and [string]$t.channel -ne $Channel) { continue }
        if ($State -and [string]$t.state -ne (Resolve-PkTaskState $State)) { continue }
        if ([string]$t.state -eq 'resolved' -and -not $AllResolved -and -not $State) {
            $at = $null
            try { $at = ([datetimeoffset]::Parse([string]$t.updatedAt, [Globalization.CultureInfo]::InvariantCulture)).DateTime.Date } catch { }
            if ($at -and $at -lt $Today.AddDays(-$script:PkResolvedDays)) { continue }
        }
        $promiseStatus = ''
        if ([string]$t.promise) {
            $r = @($ReportRows | Where-Object { $_.Id -eq [string]$t.promise }) | Select-Object -First 1
            if ($r) { $promiseStatus = [string]$r.Status }
        }
        $overdue = $false
        if ([string]$t.due -and [string]$t.state -ne 'resolved' -and (Test-PkDay ([string]$t.due))) {
            $overdue = ([datetime]::ParseExact([string]$t.due, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) -lt $Today)
        }
        $ch = Get-PkChannel $Config ([string]$t.channel)
        $rows += [pscustomobject]@{
            Id            = [string]$t.id
            Title         = [string]$t.title
            Channel       = [string]$t.channel
            ChannelTitle  = $(if ($ch) { [string]$ch.title } else { [string]$t.channel })
            State         = [string]$t.state
            Promise       = [string]$t.promise
            PromiseStatus = $promiseStatus
            Due           = [string]$t.due
            Overdue       = $overdue
            WaitingOn     = [string]$t.waitingOn
            Note          = [string]$t.note
            UpdatedAt     = [string]$t.updatedAt
        }
    }
    return , $rows
}

function Format-PkTaskLine {
    param($Row, [string]$ChannelLink)
    $l = "- **$($Row.Id)** $($Row.Title)"
    $bits = @()
    if ($ChannelLink) { $bits += "in $ChannelLink" }
    if ($Row.Promise) { $bits += $(if ($Row.PromiseStatus) { "keeps $($Row.Promise), $($Row.PromiseStatus) today" } else { "keeps $($Row.Promise)" }) }
    if ($Row.Due) { $bits += $(if ($Row.Overdue) { "was due $($Row.Due)" } else { "due $($Row.Due)" }) }
    if ($Row.WaitingOn) { $bits += "waiting on $($Row.WaitingOn)" }
    if ($bits.Count -gt 0) { $l += ' (' + ($bits -join '; ') + ')' }
    if ($Row.Note) { $l += ": $($Row.Note)" }
    return $l
}

function Format-PkTaskList {
    # Markdown lines, by state in the order the user cares about: ready for you first.
    param($Rows, [switch]$ShowChannel)
    $lines = @()
    foreach ($s in @($script:PkTaskLabels.Keys)) {
        $group = @($Rows | Where-Object { $_.State -eq $s } | Sort-Object { [int](([string]$_.Id) -replace '^task-', '') })
        if ($group.Count -eq 0) { continue }
        $label = $script:PkTaskLabels[$s]
        if ($s -eq 'resolved') { $label += " in the last $($script:PkResolvedDays) days" }
        $lines += "## $label ($($group.Count))"
        foreach ($r in $group) {
            $link = ''
            if ($ShowChannel) { $link = [string]$r.ChannelTitle }
            $lines += (Format-PkTaskLine $r $link)
        }
        $lines += ''
    }
    if ($lines.Count -eq 0) { $lines = @('No tasks.') }
    return , $lines
}

# ---- Board pages in the vault ----------------------------------------------------------

function Get-PkBoardLink {
    param($Config, [string]$Page, [string]$Label)
    $folder = ([string]$Config.board.folder).Replace('\', '/').Trim('/')
    if ($Label) { return "[[$folder/$Page|$Label]]" }
    return "[[$folder/$Page]]"
}

function Get-PkChannelLink {
    param($Config, $Channel)
    return (Get-PkBoardLink $Config ("Channels/" + [string]$Channel.id) ([string]$Channel.title))
}

function Write-PkBoardPage {
    # Writes one generated page. A page the user made (no generated-by marker in its
    # frontmatter) is never overwritten. Returns written or skipped.
    param([string]$VaultRoot, [string]$Relative, [string]$Text)
    $full = Resolve-PkVaultPath $VaultRoot $Relative
    if (Test-Path -LiteralPath $full -PathType Leaf) {
        $existing = [System.IO.File]::ReadAllText($full, $script:PkUtf8)
        $m = [regex]::Match($existing, '\A\uFEFF?---\r?\n(.*?)\r?\n---', 'Singleline')
        if (-not $m.Success -or $m.Groups[1].Value.IndexOf($script:PkBoardMarker, [StringComparison]::Ordinal) -lt 0) { return 'skipped' }
    }
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($full, $Text, $script:PkUtf8)
    return 'written'
}

function Get-PkBoardHead {
    param([string]$Title, [string]$Stamp)
    return @(
        '---',
        'tags: [project/promise-keeper, type/board]',
        $script:PkBoardMarker,
        '---',
        "# $Title",
        '',
        "Built by Promise Keeper at $Stamp. This page is rebuilt each time; change things by asking Claude or with the promises command, not here.",
        ''
    )
}

function Get-PkChannelCounts {
    param($Config, [string]$ChannelId, $ReportRows, $TaskRows)
    $promises = @((Get-PkList $Config.promises) | Where-Object { [string]$_.channel -eq $ChannelId -and [string]$_.state -ne 'archived' })
    $ids = @($promises | ForEach-Object { [string]$_.id })
    $missed = @($ReportRows | Where-Object { $ids -contains $_.Id -and ($_.Status -eq 'missed' -or ($_.PrevStatus -eq 'missed' -and $_.Status -ne 'kept')) }).Count
    $open = @($TaskRows | Where-Object { $_.Channel -eq $ChannelId -and $_.State -ne 'resolved' })
    $ready = @($open | Where-Object { $_.State -eq 'ready' }).Count
    return [pscustomobject]@{ Promises = $promises.Count; Missed = $missed; Open = $open.Count; Ready = $ready }
}

function Format-PkChannelSummary {
    param($Config, $Channel, $Counts)
    $l = '- ' + (Get-PkChannelLink $Config $Channel)
    if ([string]$Channel.state -eq 'archived') { $l += ' (archived)' }
    if ([string]$Channel.topic) { $l += ': ' + [string]$Channel.topic }
    $p = "$($Counts.Promises) promise$(if ($Counts.Promises -ne 1) { 's' })"
    if ($Counts.Missed -gt 0) { $p += " ($($Counts.Missed) missed)" }
    $t = "$($Counts.Open) open task$(if ($Counts.Open -ne 1) { 's' })"
    if ($Counts.Ready -gt 0) { $t += " ($($Counts.Ready) ready for you)" }
    return "$l. $p, $t."
}

function Write-PkBoard {
    # Builds Home, Tasks and one page per channel in the personal vault from the config,
    # the ledger and today's report. Returns one object per page: its path and written or skipped.
    param($Config, [string]$Date)
    $v = Get-PkVault $Config 'personal'
    if (-not $v) { $v = (Get-PkList $Config.vaults) | Select-Object -First 1 }
    if (-not $v) { throw 'The config lists no vaults.' }
    $root = [string]$v.path
    if (-not $Date) { $Date = (Get-PkNow).DateTime.ToString('yyyy-MM-dd') }
    $today = [datetime]::ParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $stamp = (Get-PkNow).DateTime.ToString('yyyy-MM-dd HH:mm')
    $report = Get-PkReport $Config $Date
    $tasks = Get-PkTaskRows -Config $Config -ReportRows $report -Today $today
    $folder = ([string]$Config.board.folder).Replace('\', '/').Trim('/')
    $results = @()
    $homeLink = Get-PkBoardLink $Config 'Home' 'Home'

    # Home: what needs the user, then every channel, filed by group.
    $lines = Get-PkBoardHead 'Home' $stamp
    $ready = @($tasks | Where-Object { $_.State -eq 'ready' })
    $lines += "## Ready for you ($($ready.Count))"
    if ($ready.Count -eq 0) { $lines += 'Nothing is waiting on you.' }
    foreach ($r in $ready) {
        $c = Get-PkChannel $Config $r.Channel
        $lines += (Format-PkTaskLine $r $(if ($c) { Get-PkChannelLink $Config $c } else { $r.Channel }))
    }
    $lines += ''
    $misses = @($report | Where-Object { $_.State -eq 'active' -and ($_.Status -eq 'missed' -or ($_.PrevStatus -eq 'missed' -and $_.Status -ne 'kept')) })
    if ($misses.Count -gt 0) {
        $lines += "## Missed promises ($($misses.Count))"
        foreach ($m in $misses) {
            $p = Get-PkPromise $Config $m.Id
            $c = Get-PkChannel $Config ([string]$p.channel)
            $l = "- **$($m.Id)** in $(if ($c) { Get-PkChannelLink $Config $c } else { [string]$p.channel })"
            if ($m.Fix) { $l += ". Fix: $($m.Fix)" }
            $lines += $l
        }
        $lines += ''
    }
    $lines += '## Channels'
    $lines += (Format-PkChannelSummary $Config (Get-PkChannel $Config $script:PkMainChannel) (Get-PkChannelCounts $Config $script:PkMainChannel $report $tasks))
    foreach ($c in (Get-PkList $Config.channels)) {
        if ([string]$c.id -eq $script:PkMainChannel -or [string]$c.group -or [string]$c.state -eq 'archived') { continue }
        $lines += (Format-PkChannelSummary $Config $c (Get-PkChannelCounts $Config ([string]$c.id) $report $tasks))
    }
    $lines += ''
    foreach ($g in (Get-PkList $Config.groups)) {
        $lines += "## $($g.title)"
        $members = @((Get-PkList $Config.channels) | Where-Object { [string]$_.group -eq [string]$g.id -and [string]$_.state -ne 'archived' })
        if ($members.Count -eq 0) { $lines += 'No channels in this group yet.' }
        foreach ($c in $members) { $lines += (Format-PkChannelSummary $Config $c (Get-PkChannelCounts $Config ([string]$c.id) $report $tasks)) }
        $lines += ''
    }
    $archived = @((Get-PkList $Config.channels) | Where-Object { [string]$_.state -eq 'archived' })
    if ($archived.Count -gt 0) {
        $lines += "## Archived channels ($($archived.Count))"
        foreach ($c in $archived) { $lines += ('- ' + (Get-PkChannelLink $Config $c)) }
        $lines += ''
    }
    $lines += ('All tasks: ' + (Get-PkBoardLink $Config 'Tasks' 'Tasks'))
    $rel = "$folder/Home.md"
    $results += [pscustomobject]@{ Page = $rel; Result = (Write-PkBoardPage $root $rel (($lines -join "`n") + "`n")) }

    # Tasks: every task, by state, with its channel.
    $lines = Get-PkBoardHead 'Tasks' $stamp
    $lines += "Back to $homeLink."
    $lines += ''
    $byState = Format-PkTaskList $tasks
    foreach ($l in $byState) {
        if ($l -match '^- \*\*(task-\d+)\*\*') {
            $tid = $Matches[1]
            $row = @($tasks | Where-Object { $_.Id -eq $tid })[0]
            $c = Get-PkChannel $Config $row.Channel
            $l = Format-PkTaskLine $row $(if ($c) { Get-PkChannelLink $Config $c } else { $row.Channel })
        }
        $lines += $l
    }
    $rel = "$folder/Tasks.md"
    $results += [pscustomobject]@{ Page = $rel; Result = (Write-PkBoardPage $root $rel (($lines -join "`n").TrimEnd() + "`n")) }

    # One page per channel: its topic, tasks and promises.
    foreach ($c in (Get-PkList $Config.channels)) {
        $lines = Get-PkBoardHead ([string]$c.title) $stamp
        $where = "Back to $homeLink"
        if ([string]$c.group) {
            $g = Get-PkGroup $Config ([string]$c.group)
            if ($g) { $where += ". Group: $($g.title)" }
        }
        if ([string]$c.state -eq 'archived') { $where += '. This channel is archived' }
        $lines += "$where."
        if ([string]$c.topic) { $lines += ''; $lines += [string]$c.topic }
        $lines += ''
        $lines += '## Tasks'
        $mine = @($tasks | Where-Object { $_.Channel -eq [string]$c.id })
        foreach ($l in (Format-PkTaskList $mine)) { $lines += ($l -replace '^## ', '### ') }
        $lines += ''
        $lines += '## Promises'
        $promises = @((Get-PkList $Config.promises) | Where-Object { [string]$_.channel -eq [string]$c.id -and [string]$_.state -ne 'archived' })
        if ($promises.Count -eq 0) { $lines += 'No promises in this channel.' }
        foreach ($p in $promises) {
            $r = @($report | Where-Object { $_.Id -eq [string]$p.id })[0]
            $l = "- **$($p.id)** ($($p.cadence)): $($r.Status) for $($r.Period). $($p.description)"
            if ($r.Evidence.Count -gt 0) { $l += ' Evidence: ' + ($r.Evidence -join ', ') + '.' }
            if ($r.PrevStatus -eq 'missed' -and $r.Status -ne 'kept' -and $r.Fix) { $l += " Missed $($r.PrevPeriod). Fix: $($r.Fix)" }
            elseif ($r.Status -eq 'missed' -and $r.Fix) { $l += " Fix: $($r.Fix)" }
            $lines += $l
        }
        $rel = "$folder/Channels/$($c.id).md"
        $results += [pscustomobject]@{ Page = $rel; Result = (Write-PkBoardPage $root $rel (($lines -join "`n").TrimEnd() + "`n")) }
    }
    return , $results
}

function Format-PkBoardBrief {
    # Short lines for the SessionStart context: what is ready for the user, and where the board is.
    param($Config, $ReportRows, [datetime]$Today)
    $out = @()
    $tasks = Get-PkTaskRows -Config $Config -ReportRows $ReportRows -Today $Today
    $open = @($tasks | Where-Object { $_.State -ne 'resolved' })
    if ($open.Count -eq 0) { return , $out }
    $ready = @($open | Where-Object { $_.State -eq 'ready' })
    $working = @($open | Where-Object { $_.State -eq 'working' }).Count
    $stopped = @($open | Where-Object { $_.State -eq 'stopped' }).Count
    $out += "Tasks: $($ready.Count) ready for the user, $working working, $stopped stopped."
    foreach ($r in ($ready | Select-Object -First 5)) { $out += "Ready for the user: $($r.Id) $($r.Title) ($($r.ChannelTitle))$(if ($r.Note) { ': ' + $r.Note })" }
    # Tasks the user added for Claude (on the page or in a session) are working until Claude picks them up.
    foreach ($r in (@($open | Where-Object { $_.State -eq 'working' }) | Select-Object -First 5)) { $out += "Working, for Claude: $($r.Id) $($r.Title) ($($r.ChannelTitle))$(if ($r.Note) { ': ' + $r.Note })" }
    $late = @($open | Where-Object { $_.Overdue })
    if ($late.Count -gt 0) { $out += "Past their due day: $((@($late | ForEach-Object { $_.Id + ' (due ' + $_.Due + ')' })) -join ', ')." }
    return , $out
}
