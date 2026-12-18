# Promise Keeper engine: the promises config, the ledger, keeping, verifying and the report.
# Dot-sourced by promises.ps1 (the command line) and by the hooks.
# Windows PowerShell 5.1 compatible. Keep this file ASCII-only: 5.1 reads BOM-less
# scripts in the ANSI code page. No Node, no modules, works offline.

$script:PkSchemaVersion = 3
$script:PkStates = @('suggested', 'active', 'paused', 'archived')
# Names from schema 1, renamed in schema 2 to match Claude Duet's words. Old names are still
# accepted on input and read from older configs and ledgers.
$script:PkStateAliases = @{ proposed = 'suggested'; retired = 'archived' }
$script:PkIdAliases = @{ 'cos-day-view' = 'cos-morning-brief' }
$script:PkCadences = @('daily', 'weekly', 'event', 'on-demand')
$script:PkClassRank = @{ personal = 0; team = 1; public = 2 }
$script:PkDefaultPersonalTags = @('area/health', 'area/family', 'area/home', 'area/finance', 'private', 'personal')
$script:PkUtf8 = New-Object System.Text.UTF8Encoding($false)
. (Join-Path $PSScriptRoot 'vault-schema.ps1')
# Groups, channels, tasks and the board pages (schema 3).
. (Join-Path $PSScriptRoot 'board-lib.ps1')

# ---- Small helpers ----------------------------------------------------------

function ConvertTo-PkHashtable {
    # PSCustomObject trees from ConvertFrom-Json become ordered hashtables and arrays,
    # so entries can be changed freely and written back in the same key order.
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $Value.PSObject.Properties) { $h[$p.Name] = ConvertTo-PkHashtable $p.Value }
        return $h
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in @($Value.Keys)) { $h[[string]$k] = ConvertTo-PkHashtable $Value[$k] }
        return $h
    }
    if ($Value -is [string]) { return $Value }
    if ($Value -is [System.Collections.IEnumerable]) {
        $list = New-Object System.Collections.ArrayList
        foreach ($item in $Value) { [void]$list.Add((ConvertTo-PkHashtable $item)) }
        return , $list
    }
    return $Value
}

function Get-PkList {
    # Always an array, whether the value is missing, one item or many.
    param($Value)
    if ($null -eq $Value) { return , @() }
    if ($Value -is [string]) { return , @($Value) }
    if ($Value -is [System.Collections.IDictionary]) { return , @($Value) }
    return , @($Value)
}

function Get-PkNow {
    if ($env:PROMISE_KEEPER_NOW) { return [datetimeoffset]::Parse($env:PROMISE_KEEPER_NOW, [Globalization.CultureInfo]::InvariantCulture) }
    return [datetimeoffset]::Now
}

function Format-PkTime {
    param([datetimeoffset]$Time)
    return $Time.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
}

function Get-PkIsoWeek {
    param([datetime]$Date)
    $dayIndex = ([int]$Date.DayOfWeek + 6) % 7
    $thursday = $Date.Date.AddDays(3 - $dayIndex)
    $week = [math]::Floor(($thursday.DayOfYear - 1) / 7) + 1
    return ('{0}-W{1:D2}' -f $thursday.Year, [int]$week)
}

function Get-PkUser {
    param([string]$By)
    if ($By) { return $By }
    $name = $env:PROMISE_KEEPER_USER
    if (-not $name) { $name = [string]$env:CLAUDE_PLUGIN_OPTION_MEMBER_NAME }
    if (-not $name) { $name = [string]$env:USERNAME }
    if (-not $name) { $name = [string]$env:USER }
    if (-not $name) { $name = 'unknown' }
    return $name
}

function ConvertTo-PkSafeField {
    # Ledger fields are one line and never contain the " | " separator.
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return (($Text -replace '[\r\n]+', ' ') -replace '\|', '/').Trim()
}

function Get-PkShortHash {
    param([string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $hash = $sha.ComputeHash($bytes)
    } finally { $sha.Dispose() }
    return ((($hash | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 12))
}

function Resolve-PkVaultPath {
    # Joins a vault-relative path onto the vault folder and refuses anything that leaves it
    # (.., a full path elsewhere) or goes into a hidden folder such as .obsidian.
    param([string]$VaultRoot, [string]$Relative)
    $rel = ([string]$Relative).Replace('/', '\').Trim()
    if ($rel -eq '') { throw 'No note path given.' }
    if ($rel -match '^[A-Za-z]:\\' -or $rel.StartsWith('\\')) {
        $full = [System.IO.Path]::GetFullPath($rel)
    } else {
        $full = [System.IO.Path]::GetFullPath((Join-Path $VaultRoot $rel.TrimStart('\')))
    }
    $root = [System.IO.Path]::GetFullPath($VaultRoot).TrimEnd('\') + '\'
    if (-not $full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { throw "The note path $Relative is outside the vault." }
    $inside = $full.Substring($root.Length)
    foreach ($part in ($inside -split '\\')) {
        if ($part.StartsWith('.')) { throw "The note path $Relative is in a hidden folder, which Promise Keeper never writes." }
    }
    return $full
}

function Get-PkRelativePath {
    param([string]$VaultRoot, [string]$Full)
    $root = [System.IO.Path]::GetFullPath($VaultRoot).TrimEnd('\') + '\'
    $rel = $Full
    if ($Full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { $rel = $Full.Substring($root.Length) }
    return $rel.Replace('\', '/')
}

# ---- Config -----------------------------------------------------------------

function Get-PkDefaultConfigPath {
    param([string]$PersonalVault)
    return (Join-Path (Join-Path $PersonalVault 'Promises') 'promises.json')
}

function New-PkDailyNotesPromise {
    param([string]$DailyFolder = 'Daily Notes', [string]$Promisor = 'Claude, for me')
    $folder = $DailyFolder.Replace('\', '/').Trim('/')
    return [ordered]@{
        schemaVersion   = $script:PkSchemaVersion
        id              = 'daily-notes'
        description     = 'Keep today''s daily note current: log what each session did and decided, as it happens.'
        knowledgeType   = 'daily-log'
        promisor        = $Promisor
        promisee        = 'self'
        class           = 'personal'
        vaults          = @('personal')
        folder          = $folder
        audience        = 'me'
        cadence         = 'daily'
        events          = @('task-closed', 'decision')
        kept            = [ordered]@{
            description = 'Today''s daily note exists and has a Completed section with at least one bullet.'
            check       = [ordered]@{ path = "$folder/{date}.md"; contains = @('### '); minLines = 1 }
        }
        template        = 'Past-tense bullets under the Completed heading, each ending in facet tags.'
        fix             = 'Add a Completed bullet for the work to today''s daily note, then record the keep.'
        dependsOn       = @()
        channel         = 'main'
        requiresSignoff = $false
        bundle          = ''
        state           = 'active'
        createdAt       = ''
        history         = @()
    }
}

function New-PkConfig {
    param([string]$PersonalVault, [string]$DailyFolder = 'Daily Notes')
    $now = Format-PkTime (Get-PkNow)
    $daily = New-PkDailyNotesPromise -DailyFolder $DailyFolder
    $daily.createdAt = $now
    $daily.history = @([ordered]@{ at = $now; by = (Get-PkUser); change = 'created'; state = 'active' })
    $cfg = [ordered]@{
        schemaVersion = $script:PkSchemaVersion
        ledger        = 'Promises/Promise Ledger.md'
        personalTags  = $script:PkDefaultPersonalTags
        vaults        = @([ordered]@{ name = 'personal'; path = $PersonalVault; scope = 'personal' })
        bundles       = [ordered]@{ 'chief-of-staff' = [ordered]@{ enabled = $false } }
        promises      = @($daily)
    }
    Set-PkWorkspaceDefaults $cfg
    return $cfg
}

function Resolve-PkState {
    param([string]$State)
    if ($State -and $script:PkStateAliases.ContainsKey($State)) { return $script:PkStateAliases[$State] }
    return $State
}

function Resolve-PkId {
    param([string]$Id)
    if ($Id -and $script:PkIdAliases.ContainsKey($Id)) { return $script:PkIdAliases[$Id] }
    return $Id
}

function Set-PkPromiseDefaults {
    # Fills the fields a hand-written or older promise may lack, and stamps the schema version.
    param($Promise)
    $defaults = [ordered]@{
        description = ''; knowledgeType = 'note'; promisor = 'Claude, for me'; promisee = 'self'; class = 'personal'
        vaults = @('personal'); folder = ''; audience = 'me'; cadence = 'on-demand'; events = @(); template = ''; fix = ''
        dependsOn = @(); bundle = ''; state = 'active'; createdAt = ''; history = @(); channel = 'main'
    }
    foreach ($k in $defaults.Keys) { if (-not $Promise.Contains($k)) { $Promise[$k] = $defaults[$k] } }
    if (-not $Promise.Contains('kept') -or $null -eq $Promise.kept) { $Promise.kept = [ordered]@{ description = ''; check = [ordered]@{} } }
    if (-not $Promise.kept.Contains('check') -or $null -eq $Promise.kept.check) { $Promise.kept.check = [ordered]@{} }
    if (-not $Promise.Contains('requiresSignoff')) { $Promise.requiresSignoff = $null }
    $Promise.state = Resolve-PkState ([string]$Promise.state)
    if ($Promise.Contains('id')) { $Promise.id = Resolve-PkId ([string]$Promise.id) }
    $deps = @()
    foreach ($d in (Get-PkList $Promise.dependsOn)) { $deps += (Resolve-PkId ([string]$d)) }
    $Promise.dependsOn = $deps
    $Promise.schemaVersion = $script:PkSchemaVersion
}

function Update-PkConfigSchema {
    # Brings a config (and each promise) up to the current schema version in memory.
    # Version 0 is a config written by hand without schemaVersion fields.
    param($Config)
    if (-not $Config.Contains('schemaVersion')) { $Config.schemaVersion = 0 }
    if (-not $Config.Contains('ledger') -or -not $Config.ledger) { $Config.ledger = 'Promises/Promise Ledger.md' }
    if (-not $Config.Contains('personalTags')) { $Config.personalTags = $script:PkDefaultPersonalTags }
    if (-not $Config.Contains('vaults')) { $Config.vaults = @() }
    if (-not $Config.Contains('bundles') -or $null -eq $Config.bundles) { $Config.bundles = [ordered]@{} }
    if (-not $Config.bundles.Contains('chief-of-staff')) { $Config.bundles['chief-of-staff'] = [ordered]@{ enabled = $false } }
    if (-not $Config.Contains('promises')) { $Config.promises = @() }
    foreach ($p in (Get-PkList $Config.promises)) { Set-PkPromiseDefaults $p }
    Set-PkWorkspaceDefaults $Config
    $Config.schemaVersion = $script:PkSchemaVersion
    return $Config
}

function Read-PkConfig {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "No promises config at $Path. Run: promises.ps1 init" }
    $raw = [System.IO.File]::ReadAllText($Path, $script:PkUtf8)
    $cfg = ConvertTo-PkHashtable ($raw | ConvertFrom-Json)
    return (Update-PkConfigSchema $cfg)
}

function Save-PkConfig {
    param($Config, [string]$Path)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = $Config | ConvertTo-Json -Depth 12
    $tmp = "$Path.tmp"
    [System.IO.File]::WriteAllText($tmp, $json, $script:PkUtf8)
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Get-PkVault {
    param($Config, [string]$Name)
    foreach ($v in (Get-PkList $Config.vaults)) { if ([string]$v.name -eq $Name) { return $v } }
    return $null
}

function Get-PkPromise {
    param($Config, [string]$Id)
    $Id = Resolve-PkId $Id
    foreach ($p in (Get-PkList $Config.promises)) { if ([string]$p.id -eq $Id) { return $p } }
    return $null
}

function Get-PkLedgerPath {
    param($Config)
    $homeVault = Get-PkVault $Config 'personal'
    if (-not $homeVault) { $homeVault = (Get-PkList $Config.vaults) | Select-Object -First 1 }
    if (-not $homeVault) { throw 'The config lists no vaults.' }
    return (Join-Path ([string]$homeVault.path) ([string]$Config.ledger).Replace('/', '\'))
}

function Test-PkSignoffRequired {
    # Explicit requiresSignoff wins; otherwise a promise that writes to a non-personal
    # vault or is kept for someone other than the promisor needs a yes before each write.
    param($Config, $Promise)
    if ($Promise.requiresSignoff -eq $true) { return $true }
    if ($Promise.requiresSignoff -eq $false) { return $false }
    if ([string]$Promise.promisee -ne '' -and [string]$Promise.promisee -ne 'self') { return $true }
    foreach ($vn in (Get-PkList $Promise.vaults)) {
        $v = Get-PkVault $Config ([string]$vn)
        if ($v -and [string]$v.scope -ne 'personal') { return $true }
    }
    return $false
}

function Test-PkRouting {
    # Returns '' when every vault the promise names exists and may hold its class of
    # content, else the reason it may not. A personal-class promise never goes to a
    # team or public vault; a team-class promise never goes to a public one.
    param($Config, $Promise)
    $class = [string]$Promise.class
    if (-not $script:PkClassRank.ContainsKey($class)) { return "Unknown class '$class' (use personal, team or public)." }
    foreach ($vn in (Get-PkList $Promise.vaults)) {
        $v = Get-PkVault $Config ([string]$vn)
        if (-not $v) { return "The promise names a vault '$vn' that the config does not list." }
        $scope = [string]$v.scope
        if (-not $script:PkClassRank.ContainsKey($scope)) { return "Vault '$vn' has an unknown scope '$scope'." }
        if ($script:PkClassRank[$scope] -gt $script:PkClassRank[$class]) {
            return "A $class promise can't write to the $scope vault '$vn'. Personal content never goes to a team or public vault."
        }
    }
    return ''
}

function Test-PkPromiseEntry {
    # Validates one promise entry against the config. Returns a list of problems.
    param($Config, $Promise)
    $problems = @()
    if ([string]$Promise.id -notmatch '^[a-z0-9][a-z0-9-]{0,63}$') { $problems += 'id must be kebab-case (a-z, 0-9, -).' }
    if (-not [string]$Promise.description) { $problems += 'description is empty.' }
    if ($script:PkStates -notcontains [string]$Promise.state) { $problems += "state must be one of: $($script:PkStates -join ', ')." }
    if ($script:PkCadences -notcontains [string]$Promise.cadence) { $problems += "cadence must be one of: $($script:PkCadences -join ', ')." }
    if ((Get-PkList $Promise.vaults).Count -eq 0) { $problems += 'vaults is empty.' }
    $route = Test-PkRouting $Config $Promise
    if ($route) { $problems += $route }
    if (-not $Promise.kept -or -not [string]$Promise.kept.description) { $problems += 'kept.description (the definition of kept) is empty.' }
    if ([string]$Promise.channel -and -not (Get-PkChannel $Config ([string]$Promise.channel))) { $problems += "channel names an unknown channel '$($Promise.channel)'." }
    foreach ($d in (Get-PkList $Promise.dependsOn)) {
        if ([string]$d -eq [string]$Promise.id) { $problems += 'A promise cannot depend on itself.' }
        elseif (-not (Get-PkPromise $Config ([string]$d))) { $problems += "dependsOn names an unknown promise '$d'." }
    }
    return , $problems
}

# ---- Ledger -----------------------------------------------------------------

function Initialize-PkLedger {
    param([string]$Path)
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return }
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $head = @(
        '---',
        'tags: [project/promise-keeper, type/ledger]',
        '---',
        '# Promise Ledger',
        '',
        'Append-only. One line per keep, miss or change, written by Promise Keeper. Do not edit lines; add a correction instead.',
        '',
        ''
    ) -join "`n"
    [System.IO.File]::WriteAllText($Path, $head, $script:PkUtf8)
}

function Add-PkLedgerLine {
    # $Event is a PowerShell automatic variable, so the event kind is $Kind.
    param($Config, [string]$Kind, [string]$Id, [hashtable]$Fields)
    $path = Get-PkLedgerPath $Config
    Initialize-PkLedger $path
    # The parentheses matter: a comma binds tighter than +, so without them the time,
    # event and id would join into one field.
    $parts = @(('- ' + (Format-PkTime (Get-PkNow))), $Kind, $Id)
    foreach ($k in @('vault', 'note', 'sha', 'by', 'signoff', 'detail')) {
        if ($Fields -and $Fields.ContainsKey($k) -and [string]$Fields[$k] -ne '') { $parts += ($k + '=' + (ConvertTo-PkSafeField ([string]$Fields[$k]))) }
    }
    $line = ($parts -join ' | ') + "`n"
    $existing = [System.IO.File]::ReadAllText($path, $script:PkUtf8)
    if ($existing.Length -gt 0 -and -not $existing.EndsWith("`n")) { $line = "`n" + $line }
    [System.IO.File]::AppendAllText($path, $line, $script:PkUtf8)
    return $line.Trim()
}

function Read-PkLedger {
    # Parses the ledger into objects: At (datetimeoffset), Day (yyyy-MM-dd local at write),
    # Event, Id, and the key=value fields.
    param($Config)
    $path = Get-PkLedgerPath $Config
    $entries = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return , $entries }
    foreach ($line in [System.IO.File]::ReadAllLines($path, $script:PkUtf8)) {
        if ($line -notmatch '^- \d{4}-\d{2}-\d{2}T') { continue }
        $parts = $line.Substring(2) -split ' \| '
        if ($parts.Count -lt 3) { continue }
        try { $at = [datetimeoffset]::Parse($parts[0], [Globalization.CultureInfo]::InvariantCulture) } catch { continue }
        # Seq is the line's place in the ledger. Times are to the second, so two lines can share
        # one; Seq keeps them in the order they were written.
        $e = [ordered]@{ At = $at; Seq = $entries.Count; Day = $parts[0].Substring(0, 10); Event = $parts[1].Trim(); Id = (Resolve-PkId $parts[2].Trim()) }
        for ($i = 3; $i -lt $parts.Count; $i++) {
            $kv = $parts[$i]
            $eq = $kv.IndexOf('=')
            if ($eq -gt 0) { $e[$kv.Substring(0, $eq).Trim()] = $kv.Substring($eq + 1).Trim() }
        }
        [void]$entries.Add([pscustomobject]$e)
    }
    return , $entries
}

# ---- Lifecycle ----------------------------------------------------------------

function Add-PkHistory {
    param($Promise, [string]$Change, [string]$By, [string]$Reason, $OldTerms)
    $h = [ordered]@{ at = (Format-PkTime (Get-PkNow)); by = (Get-PkUser $By); change = $Change; state = [string]$Promise.state }
    if ($Reason) { $h.reason = $Reason }
    if ($null -ne $OldTerms) { $h.oldTerms = $OldTerms }
    $list = New-Object System.Collections.ArrayList
    foreach ($x in (Get-PkList $Promise.history)) { [void]$list.Add($x) }
    [void]$list.Add($h)
    $Promise.history = $list
}

function Add-PkPromise {
    param($Config, $Entry, [string]$By)
    $now = Format-PkTime (Get-PkNow)
    $p = ConvertTo-PkHashtable $Entry
    if (-not $p.Contains('state') -or -not $p.state) { $p.state = 'active' }
    Set-PkPromiseDefaults $p
    if (Get-PkPromise $Config ([string]$p.id)) { throw "A promise with id '$($p.id)' already exists. Renegotiate it instead." }
    $problems = Test-PkPromiseEntry $Config $p
    if ($problems.Count -gt 0) { throw ('The promise was not added: ' + ($problems -join ' ')) }
    $p.createdAt = $now
    $p.history = @()
    Add-PkHistory $p 'created' $By '' $null
    $list = New-Object System.Collections.ArrayList
    foreach ($x in (Get-PkList $Config.promises)) { [void]$list.Add($x) }
    [void]$list.Add($p)
    $Config.promises = $list
    [void](Add-PkLedgerLine $Config 'created' ([string]$p.id) @{ by = (Get-PkUser $By); detail = "state $($p.state)" })
    return $p
}

function Set-PkState {
    param($Config, [string]$Id, [string]$State, [string]$By, [string]$Reason)
    $p = Get-PkPromise $Config $Id
    if (-not $p) { throw "No promise with id '$Id'." }
    $State = Resolve-PkState $State
    if ($script:PkStates -notcontains $State) { throw "State must be one of: $($script:PkStates -join ', ')." }
    if ([string]$p.state -eq 'archived' -and $State -ne 'archived') { throw "'$Id' is archived. Add a new promise instead of reviving it." }
    $old = [string]$p.state
    if ($old -eq $State) { return $p }
    $p.state = $State
    $change = switch ($State) { 'active' { if ($old -eq 'paused') { 'resumed' } else { 'activated' } } 'paused' { 'paused' } 'archived' { 'archived' } default { $State } }
    Add-PkHistory $p $change $By $Reason $null
    [void](Add-PkLedgerLine $Config $change $Id @{ by = (Get-PkUser $By); detail = (@("was $old", $Reason) | Where-Object { $_ }) -join '; ' })
    return $p
}

function Update-PkTerms {
    # Renegotiation: changes scope, cadence, audience or other terms. The old terms stay
    # in the promise's history and a ledger line records the change; history is never lost.
    param($Config, [string]$Id, $Changes, [string]$By, [string]$Reason)
    $p = Get-PkPromise $Config $Id
    if (-not $p) { throw "No promise with id '$Id'." }
    if ([string]$p.state -eq 'archived') { throw "'$Id' is archived." }
    $changes = ConvertTo-PkHashtable $Changes
    $protected = @('id', 'history', 'createdAt', 'schemaVersion', 'state')
    $old = [ordered]@{}
    $candidate = ConvertTo-PkHashtable (($p | ConvertTo-Json -Depth 12) | ConvertFrom-Json)
    foreach ($k in @($changes.Keys)) {
        if ($protected -contains $k) { throw "Renegotiation can't change '$k'." }
        $old[$k] = $p[$k]
        $candidate[$k] = $changes[$k]
    }
    if ($old.Count -eq 0) { throw 'No changes given.' }
    $problems = Test-PkPromiseEntry $Config $candidate
    if ($problems.Count -gt 0) { throw ('The new terms were not accepted: ' + ($problems -join ' ')) }
    foreach ($k in @($changes.Keys)) { $p[$k] = $changes[$k] }
    Add-PkHistory $p 'renegotiated' $By $Reason $old
    [void](Add-PkLedgerLine $Config 'renegotiated' $Id @{ by = (Get-PkUser $By); detail = ('changed ' + ((@($changes.Keys)) -join ', ') + $(if ($Reason) { "; $Reason" } else { '' })) })
    return $p
}

# ---- Keeping ------------------------------------------------------------------

function Expand-PkPattern {
    param([string]$Pattern, [datetimeoffset]$Time)
    $d = $Time.DateTime
    return $Pattern.Replace('{date}', $d.ToString('yyyy-MM-dd')).Replace('{yyyy}', $d.ToString('yyyy')).Replace('{MM}', $d.ToString('MM')).Replace('{week}', (Get-PkIsoWeek $d))
}

function Test-PkKeptCheck {
    # Applies the promise's testable definition of kept to one written note.
    # Returns '' when it passes, else what failed.
    param($Promise, [string]$VaultRoot, [string]$FullPath, [datetimeoffset]$Time)
    if (-not (Test-Path -LiteralPath $FullPath -PathType Leaf)) { return 'the note is not there' }
    $check = $null
    if ($Promise.kept -and $Promise.kept.Contains('check')) { $check = $Promise.kept.check }
    if (-not $check) { return '' }
    $rel = Get-PkRelativePath $VaultRoot $FullPath
    if ($check.Contains('path') -and [string]$check.path) {
        $want = (Expand-PkPattern ([string]$check.path) $Time).Replace('\', '/')
        if ($rel -notlike $want) { return "the note is not at $want" }
    }
    $text = [System.IO.File]::ReadAllText($FullPath, $script:PkUtf8)
    $body = $text
    $fm = @{}
    $m = [regex]::Match($text, '\A\uFEFF?---\r?\n(.*?)\r?\n---[ \t]*(\r?\n|\z)', 'Singleline')
    if ($m.Success) {
        $body = $text.Substring($m.Length)
        foreach ($l in ($m.Groups[1].Value -split '\r?\n')) {
            if ($l -match '^([A-Za-z_][A-Za-z0-9_-]*):\s*(.*)$') { $fm[$Matches[1].ToLowerInvariant()] = $Matches[2].Trim().Trim('"', "'") }
        }
    }
    if ($check.Contains('frontmatter') -and $check.frontmatter) {
        foreach ($k in @($check.frontmatter.Keys)) {
            $want = [string]$check.frontmatter[$k]
            $have = [string]$fm[$k.ToLowerInvariant()]
            if ($want -eq '*') { if (-not $have) { return "frontmatter $k is missing" } }
            elseif ($have -ne $want) { return "frontmatter $k is '$have', not '$want'" }
        }
    }
    foreach ($c in (Get-PkList $check.contains)) {
        if ([string]$c -and $text.IndexOf([string]$c, [StringComparison]::Ordinal) -lt 0) { return "the note does not contain '$c'" }
    }
    if ($check.Contains('minLines') -and [int]$check.minLines -gt 0) {
        $n = @(($body -split '\r?\n') | Where-Object { $_.Trim() -ne '' -and $_.Trim() -notmatch '^#' }).Count
        if ($n -lt [int]$check.minLines) { return "the note has $n lines of content, fewer than $($check.minLines)" }
    }
    return ''
}

function Get-PkSignoffProblem {
    param($Config, $Promise, [string]$SignedOffBy)
    if ((Test-PkSignoffRequired $Config $Promise) -and -not $SignedOffBy) {
        return "'$($Promise.id)' writes to a shared vault or for someone else, so it needs the promisor's yes before each write. Ask them, then pass -SignedOffBy with their name."
    }
    return ''
}

function Invoke-PkKeep {
    # Records a keep for a note that was just written: reads it back, applies the
    # definition of kept, and writes a kept line with evidence (path, time, hash) or a
    # missed line saying why. Returns the result; never silent.
    param($Config, [string]$Id, [string]$VaultName, [string]$Note, [string]$By, [string]$SignedOffBy)
    $p = Get-PkPromise $Config $Id
    if (-not $p) { throw "No promise with id '$Id'." }
    if ([string]$p.state -ne 'active') { throw "'$Id' is $($p.state), not active, so there is nothing to keep." }
    if (-not $VaultName) { $VaultName = [string]((Get-PkList $p.vaults) | Select-Object -First 1) }
    if ((Get-PkList $p.vaults) -notcontains $VaultName) { throw "'$Id' does not route to the vault '$VaultName'." }
    $route = Test-PkRouting $Config $p
    if ($route) { return [pscustomobject]@{ Result = 'refused'; Reason = $route } }
    $sign = Get-PkSignoffProblem $Config $p $SignedOffBy
    if ($sign) { return [pscustomobject]@{ Result = 'refused'; Reason = $sign } }
    $v = Get-PkVault $Config $VaultName
    $now = Get-PkNow
    $who = Get-PkUser $By
    $full = Resolve-PkVaultPath ([string]$v.path) $Note
    $rel = Get-PkRelativePath ([string]$v.path) $full
    $link = '[[' + ($rel -replace '\.md$', '') + ']]'
    $why = Test-PkKeptCheck $p ([string]$v.path) $full $now
    if ($why) {
        $line = Add-PkLedgerLine $Config 'missed' $Id @{ vault = $VaultName; note = $link; by = $who; detail = "write not verified: $why" }
        return [pscustomobject]@{ Result = 'missed'; Reason = $why; Line = $line }
    }
    $sha = Get-PkShortHash $full
    $line = Add-PkLedgerLine $Config 'kept' $Id @{ vault = $VaultName; note = $link; sha = $sha; by = $who; signoff = $SignedOffBy }
    return [pscustomobject]@{ Result = 'kept'; Note = $rel; Sha = $sha; Line = $line }
}

function Find-PkPersonalTag {
    param($Config, [string]$Text)
    foreach ($t in (Get-PkList $Config.personalTags)) {
        $tag = ([string]$t).TrimStart('#')
        if ($tag -and $Text -match ('(?i)(^|\s)#' + [regex]::Escape($tag) + '(\s|/|$)')) { return $tag }
    }
    return ''
}

function Invoke-PkAppend {
    # Writes for a promise the safe way for shared notes: re-reads the note, appends (never
    # overwrites), adds attribution for a non-personal vault, reads it back, then records the keep.
    param($Config, [string]$Id, [string]$VaultName, [string]$Note, [string]$Text, [string]$By, [string]$SignedOffBy)
    $p = Get-PkPromise $Config $Id
    if (-not $p) { throw "No promise with id '$Id'." }
    if ([string]$p.state -ne 'active') { throw "'$Id' is $($p.state), not active." }
    if (-not $VaultName) { $VaultName = [string]((Get-PkList $p.vaults) | Select-Object -First 1) }
    if ((Get-PkList $p.vaults) -notcontains $VaultName) { throw "'$Id' does not route to the vault '$VaultName'." }
    $route = Test-PkRouting $Config $p
    if ($route) { return [pscustomobject]@{ Result = 'refused'; Reason = $route } }
    $sign = Get-PkSignoffProblem $Config $p $SignedOffBy
    if ($sign) { return [pscustomobject]@{ Result = 'refused'; Reason = $sign } }
    $v = Get-PkVault $Config $VaultName
    $who = Get-PkUser $By
    if ([string]$v.scope -ne 'personal') {
        $tag = Find-PkPersonalTag $Config $Text
        if ($tag) { return [pscustomobject]@{ Result = 'refused'; Reason = "The text carries the personal tag #$tag, so it can't go to the $($v.scope) vault '$VaultName'." } }
    }
    $full = Resolve-PkVaultPath ([string]$v.path) $Note
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $block = $Text.TrimEnd()
    if ([string]$v.scope -ne 'personal') {
        $block += "`n<!-- kept by $(ConvertTo-PkSafeField $who) at $(Format-PkTime (Get-PkNow)) for promise $Id -->"
    }
    $before = ''
    if (Test-Path -LiteralPath $full -PathType Leaf) { $before = [System.IO.File]::ReadAllText($full, $script:PkUtf8) }
    $sep = ''
    if ($before.Length -gt 0 -and -not $before.EndsWith("`n")) { $sep = "`n" }
    try {
        [System.IO.File]::AppendAllText($full, $sep + $block + "`n", $script:PkUtf8)
    } catch {
        $link = '[[' + ((Get-PkRelativePath ([string]$v.path) $full) -replace '\.md$', '') + ']]'
        $line = Add-PkLedgerLine $Config 'missed' $Id @{ vault = $VaultName; note = $link; by = $who; detail = 'write failed: ' + $_.Exception.Message }
        return [pscustomobject]@{ Result = 'missed'; Reason = 'the write failed: ' + $_.Exception.Message; Line = $line }
    }
    $after = [System.IO.File]::ReadAllText($full, $script:PkUtf8)
    if (-not $after.StartsWith($before) -or $after.IndexOf($block, [StringComparison]::Ordinal) -lt 0) {
        $link = '[[' + ((Get-PkRelativePath ([string]$v.path) $full) -replace '\.md$', '') + ']]'
        $line = Add-PkLedgerLine $Config 'missed' $Id @{ vault = $VaultName; note = $link; by = $who; detail = 'read-back did not show the appended text' }
        return [pscustomobject]@{ Result = 'missed'; Reason = 'the read-back did not show the appended text'; Line = $line }
    }
    return (Invoke-PkKeep $Config $Id $VaultName $Note $By $SignedOffBy)
}

function Invoke-PkVerify {
    # Checks a promise whose definition of kept names one path (after {date} and the like
    # are filled in), in every vault it routes to, and records kept or missed. For the
    # scheduled check of a daily or weekly promise.
    param($Config, [string]$Id, [string]$By)
    $p = Get-PkPromise $Config $Id
    if (-not $p) { throw "No promise with id '$Id'." }
    if (-not $p.kept -or -not $p.kept.Contains('check') -or -not [string]$p.kept.check.path) { throw "'$Id' has no kept.check.path, so it can only be kept by recording a note." }
    $now = Get-PkNow
    $rel = Expand-PkPattern ([string]$p.kept.check.path) $now
    if ($rel.Contains('*') -or $rel.Contains('?')) { throw "'$Id' has a wildcard path; record keeps with the note written instead." }
    $results = @()
    foreach ($vn in (Get-PkList $p.vaults)) {
        $v = Get-PkVault $Config ([string]$vn)
        $full = Resolve-PkVaultPath ([string]$v.path) $rel
        $why = Test-PkKeptCheck $p ([string]$v.path) $full $now
        if ($why) {
            $line = Add-PkLedgerLine $Config 'missed' $Id @{ vault = [string]$vn; note = '[[' + ($rel -replace '\.md$', '') + ']]'; by = (Get-PkUser $By); detail = "verify: $why" }
            $results += [pscustomobject]@{ Vault = [string]$vn; Result = 'missed'; Reason = $why; Line = $line }
        } else {
            $sha = Get-PkShortHash $full
            $line = Add-PkLedgerLine $Config 'kept' $Id @{ vault = [string]$vn; note = '[[' + ($rel -replace '\.md$', '') + ']]'; sha = $sha; by = (Get-PkUser $By); detail = 'verify' }
            $results += [pscustomobject]@{ Vault = [string]$vn; Result = 'kept'; Sha = $sha; Line = $line }
        }
    }
    return , $results
}

# ---- Report and health --------------------------------------------------------

function Get-PkPeriod {
    # The period a day falls in for a cadence: the day itself, or its ISO week.
    param([string]$Cadence, [datetime]$Day)
    if ($Cadence -eq 'weekly') {
        $start = $Day.Date.AddDays(-(([int]$Day.DayOfWeek + 6) % 7))
        return [pscustomobject]@{ Label = (Get-PkIsoWeek $Day); Start = $start; End = $start.AddDays(6) }
    }
    return [pscustomobject]@{ Label = $Day.ToString('yyyy-MM-dd'); Start = $Day.Date; End = $Day.Date }
}

function Get-PkPeriodStatus {
    # kept | missed | due | not due for one promise in one period.
    # A kept line counts only with evidence (a note and a hash); no evidence, not kept.
    param($Promise, $Entries, $Period, [datetime]$Today)
    $mine = @($Entries | Where-Object {
            $_.Id -eq [string]$Promise.id -and
            ([datetime]$_.Day) -ge $Period.Start -and ([datetime]$_.Day) -le $Period.End })
    $outcomes = @($mine | Where-Object { $_.Event -eq 'kept' -or $_.Event -eq 'missed' } | Sort-Object At, Seq)
    $created = $null
    if ([string]$Promise.createdAt) { try { $created = ([datetimeoffset]::Parse([string]$Promise.createdAt, [Globalization.CultureInfo]::InvariantCulture)).DateTime.Date } catch { } }
    if ($created -and $created -gt $Period.End) { return 'not due' }
    $cad = [string]$Promise.cadence
    if ($cad -eq 'event') {
        $dues = @($mine | Where-Object { $_.Event -eq 'due' } | Sort-Object At, Seq)
        foreach ($d in $dues) {
            $after = @($outcomes | Where-Object { $_.At -ge $d.At })
            if (@($after | Where-Object { $_.Event -eq 'kept' -and $_.sha }).Count -gt 0) { continue }
            if (@($after | Where-Object { $_.Event -eq 'missed' }).Count -gt 0) { return 'missed' }
            if ($Period.End -lt $Today) { return 'missed' } else { return 'due' }
        }
    }
    if ($outcomes.Count -gt 0) {
        $last = $outcomes[-1]
        if ($last.Event -eq 'kept' -and $last.sha) { return 'kept' }
        return 'missed'
    }
    if ($cad -eq 'daily' -or $cad -eq 'weekly') {
        if ($Period.End -lt $Today) { return 'missed' }
        return 'due'
    }
    return 'not due'
}

function Get-PkHealth {
    # Kept rate over the last N days (daily and weekly promises count periods; event and
    # on-demand promises count keeps against misses), the last kept day and open misses.
    param($Promise, $Entries, [datetime]$Today, [int]$Days)
    $kept = 0; $missed = 0
    $cad = [string]$Promise.cadence
    $from = $Today.AddDays(-($Days - 1))
    if ($cad -eq 'daily' -or $cad -eq 'weekly' -or $cad -eq 'event') {
        $seen = @{}
        for ($d = $from; $d -le $Today; $d = $d.AddDays(1)) {
            $period = Get-PkPeriod $cad $d
            if ($seen.ContainsKey($period.Label)) { continue }
            $seen[$period.Label] = $true
            $s = Get-PkPeriodStatus $Promise $Entries $period $Today
            if ($s -eq 'kept') { $kept++ } elseif ($s -eq 'missed') { $missed++ }
        }
    } else {
        $kept = @($Entries | Where-Object { $_.Id -eq [string]$Promise.id -and $_.Event -eq 'kept' -and $_.sha -and ([datetime]$_.Day) -ge $from }).Count
        $missed = @($Entries | Where-Object { $_.Id -eq [string]$Promise.id -and $_.Event -eq 'missed' -and ([datetime]$_.Day) -ge $from }).Count
    }
    $rate = $null
    if (($kept + $missed) -gt 0) { $rate = [math]::Round(100.0 * $kept / ($kept + $missed)) }
    return [pscustomobject]@{ Kept = $kept; Missed = $missed; Rate = $rate }
}

function Get-PkConsecutiveMisses {
    param($Promise, $Entries, [datetime]$Today)
    $cad = [string]$Promise.cadence
    if ($cad -ne 'daily' -and $cad -ne 'weekly') { return 0 }
    $count = 0
    $step = if ($cad -eq 'weekly') { 7 } else { 1 }
    $d = $Today.AddDays(-$step)
    for ($i = 0; $i -lt 30; $i++) {
        $s = Get-PkPeriodStatus $Promise $Entries (Get-PkPeriod $cad $d) $Today
        if ($s -eq 'missed') { $count++ } elseif ($s -eq 'not due') { break } else { break }
        $d = $d.AddDays(-$step)
    }
    return $count
}

function Get-PkReport {
    # One row per promise for a day: its status, health, evidence links and any risk.
    param($Config, [string]$Date)
    $entries = Read-PkLedger $Config
    if ($Date) { $today = [datetime]::ParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
    else { $today = (Get-PkNow).DateTime.Date }
    $rows = @()
    foreach ($p in (Get-PkList $Config.promises)) {
        $state = [string]$p.state
        $period = Get-PkPeriod ([string]$p.cadence) $today
        if ($state -eq 'active') { $status = Get-PkPeriodStatus $p $entries $period $today } else { $status = $state }
        # The period before this one, so a miss yesterday (or last week) stays open until kept.
        $prevPeriod = Get-PkPeriod ([string]$p.cadence) $period.Start.AddDays(-1)
        $prevStatus = ''
        if ($state -eq 'active' -and ([string]$p.cadence -eq 'daily' -or [string]$p.cadence -eq 'weekly')) { $prevStatus = Get-PkPeriodStatus $p $entries $prevPeriod $today }
        $h7 = Get-PkHealth $p $entries $today 7
        $h30 = Get-PkHealth $p $entries $today 30
        $lastKept = @($entries | Where-Object { $_.Id -eq [string]$p.id -and $_.Event -eq 'kept' -and $_.sha } | Sort-Object At, Seq | Select-Object -Last 1)
        $evidence = @($entries | Where-Object { $_.Id -eq [string]$p.id -and $_.Event -eq 'kept' -and $_.sha -and ([datetime]$_.Day) -ge $period.Start -and ([datetime]$_.Day) -le $period.End } | ForEach-Object { $_.note } | Select-Object -Unique)
        $streak = 0
        if ($state -eq 'active') { $streak = Get-PkConsecutiveMisses $p $entries $today }
        $rows += [pscustomobject]@{
            Id          = [string]$p.id
            Description = [string]$p.description
            State       = $state
            Status      = $status
            Period      = $period.Label
            PrevStatus  = $prevStatus
            PrevPeriod  = $prevPeriod.Label
            Cadence     = [string]$p.cadence
            Vaults      = ((Get-PkList $p.vaults) -join ', ')
            Bundle      = [string]$p.bundle
            Evidence    = $evidence
            LastKept    = $(if ($lastKept.Count -gt 0) { $lastKept[0].Day } else { '' })
            Rate7       = $h7.Rate
            Rate30      = $h30.Rate
            OpenMisses  = $h7.Missed
            MissStreak  = $streak
            Fix         = [string]$p.fix
            DependsOn   = @(Get-PkList $p.dependsOn)
            AtRisk      = @()
            Broken      = ($streak -ge 3)
        }
    }
    foreach ($r in $rows) {
        foreach ($d in $r.DependsOn) {
            $up = $rows | Where-Object { $_.Id -eq [string]$d } | Select-Object -First 1
            if ($up -and ($up.Status -eq 'missed' -or ($up.PrevStatus -eq 'missed' -and $up.Status -ne 'kept') -or $up.Broken)) { $r.AtRisk += [string]$d }
        }
    }
    return , $rows
}

function Format-PkReport {
    param($Rows, [string]$Date)
    $lines = @("# Promise report for $Date", '')
    $order = @('missed', 'due', 'kept', 'not due', 'suggested', 'paused', 'archived')
    foreach ($s in $order) {
        $group = @($Rows | Where-Object { $_.Status -eq $s })
        if ($group.Count -eq 0) { continue }
        $lines += "## $($s.Substring(0,1).ToUpper() + $s.Substring(1)) ($($group.Count))"
        foreach ($r in $group) {
            $l = "- **$($r.Id)** ($($r.Cadence), $($r.Period)): $($r.Description)"
            if ($r.Evidence.Count -gt 0) { $l += ' Evidence: ' + ($r.Evidence -join ', ') + '.' }
            if ($r.State -eq 'active') {
                $h = 'Health: ' + $(if ($null -ne $r.Rate7) { "$($r.Rate7)% kept over 7 days" } else { 'no history over 7 days' })
                $h += $(if ($null -ne $r.Rate30) { ", $($r.Rate30)% over 30" } else { '' })
                $h += $(if ($r.LastKept) { ", last kept $($r.LastKept)." } else { ', never kept yet.' })
                $l += ' ' + $h
            }
            if ($r.PrevStatus -eq 'missed' -and $r.Status -ne 'kept') { $l += " Missed $($r.PrevPeriod) and not yet made good." }
            if (($r.Status -eq 'missed' -or $r.PrevStatus -eq 'missed') -and $r.Fix) { $l += " Fix: $($r.Fix)" }
            if ($r.Broken) { $l += " Missed $($r.MissStreak) periods in a row: worth renegotiating or retiring." }
            if ($r.AtRisk.Count -gt 0) { $l += ' At risk: depends on ' + ($r.AtRisk -join ', ') + ', which is missed or broken.' }
            $lines += $l
        }
        $lines += ''
    }
    return ($lines -join "`n").TrimEnd()
}

function Format-PkBrief {
    # Short lines for the SessionStart context: open misses with their one-step fix,
    # and what is due today.
    param($Rows)
    $out = @()
    foreach ($r in ($Rows | Where-Object { $_.State -eq 'active' })) {
        if ($r.Status -eq 'missed') {
            $fix = if ($r.Fix) { $r.Fix } else { 'Do the write it describes now, then record the keep.' }
            $out += "Missed promise: $($r.Id) for $($r.Period) ($($r.Description)) One step to fix: $fix"
        } elseif ($r.PrevStatus -eq 'missed' -and $r.Status -ne 'kept') {
            $fix = if ($r.Fix) { $r.Fix } else { 'Do the write it describes now, then record the keep.' }
            $out += "Missed promise: $($r.Id) for $($r.PrevPeriod) ($($r.Description)) One step to fix: $fix"
        }
        if ($r.Broken) {
            $out += "Promise $($r.Id) was missed $($r.MissStreak) periods in a row before today: suggest renegotiating or retiring it."
        }
        if ($r.AtRisk.Count -gt 0) { $out += "Promise $($r.Id) is at risk: it depends on $($r.AtRisk -join ', ')." }
    }
    return , $out
}

# ---- Bundles ------------------------------------------------------------------

function Get-PkBundleFile {
    param([string]$PluginRoot, [string]$Name)
    if ($Name -notmatch '^[a-z0-9-]+$') { throw "Bad bundle name '$Name'." }
    return (Join-Path (Join-Path (Join-Path $PluginRoot 'bundles') $Name) 'bundle.json')
}

function Set-PkBundle {
    # Opting in adds the bundle's promise templates (new ones only) and resumes any it
    # paused; opting out pauses them. The bundle's history stays in the ledger.
    param($Config, [string]$PluginRoot, [string]$Name, [bool]$Enabled, [string]$By)
    $file = Get-PkBundleFile $PluginRoot $Name
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "No bundle named '$Name'." }
    $bundle = ConvertTo-PkHashtable ([System.IO.File]::ReadAllText($file, $script:PkUtf8) | ConvertFrom-Json)
    if (-not $Config.bundles.Contains($Name)) { $Config.bundles[$Name] = [ordered]@{ enabled = $false } }
    $added = @(); $changed = @()
    if ($Enabled) {
        foreach ($t in (Get-PkList $bundle.promises)) {
            $existing = Get-PkPromise $Config ([string]$t.id)
            if ($existing) {
                if ([string]$existing.bundle -eq $Name -and [string]$existing.state -eq 'paused') { [void](Set-PkState $Config ([string]$t.id) 'active' $By "bundle $Name enabled"); $changed += [string]$t.id }
                continue
            }
            $entry = ConvertTo-PkHashtable $t
            $entry.bundle = $Name
            # {daily} in a template is the daily notes folder of this vault's daily-notes promise.
            $dailyFolder = 'Daily Notes'
            $dn = Get-PkPromise $Config 'daily-notes'
            if ($dn -and [string]$dn.folder) { $dailyFolder = [string]$dn.folder }
            if ($entry.Contains('folder')) { $entry.folder = ([string]$entry.folder).Replace('{daily}', $dailyFolder) }
            if ($entry.kept -and $entry.kept.check -and $entry.kept.check.Contains('path')) { $entry.kept.check.path = ([string]$entry.kept.check.path).Replace('{daily}', $dailyFolder) }
            if (-not $entry.Contains('state')) { $entry.state = 'active' }
            [void](Add-PkPromise $Config $entry $By)
            $added += [string]$t.id
        }
    } else {
        foreach ($p in (Get-PkList $Config.promises)) {
            if ([string]$p.bundle -eq $Name -and [string]$p.state -eq 'active') { [void](Set-PkState $Config ([string]$p.id) 'paused' $By "bundle $Name disabled"); $changed += [string]$p.id }
        }
    }
    $Config.bundles[$Name].enabled = $Enabled
    [void](Add-PkLedgerLine $Config $(if ($Enabled) { 'bundle-enabled' } else { 'bundle-disabled' }) $Name @{ by = (Get-PkUser $By) })
    return [pscustomobject]@{ Bundle = $Name; Enabled = $Enabled; Added = $added; Changed = $changed }
}

function Test-PkBundleEnabled {
    param($Config, [string]$Name)
    return ($Config.bundles.Contains($Name) -and $Config.bundles[$Name].enabled -eq $true)
}
