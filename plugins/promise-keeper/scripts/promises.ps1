<#
Promise Keeper command line. Every write the plugin makes for a promise goes through here,
so each one is checked, read back and recorded in the ledger.

  promises.ps1 [-Config <promises.json>] [-Vault <personal vault>] <command> [options]

Commands
  init                       Write Promises/promises.json and the ledger in the personal vault.
  list                       Every promise with its state.
  show -Id <id>              One promise, its terms and its history.
  add -File <entry.json>     Add a promise (validated: routing, definition of kept, dependencies).
  set-state -Id <id> -State <active|paused|retired|proposed> [-Reason <text>]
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
    [string]$Action = ''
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
        'kept' { Write-Output "Kept: $Id, $($Result.Note) (sha $($Result.Sha))." ; exit 0 }
        'missed' { Write-Output "Missed: $Id. $($Result.Reason). The miss is in the ledger, and the next session will raise it."; exit 3 }
        'refused' { Write-Output "Refused: $($Result.Reason)"; exit 2 }
    }
}

function Read-JsonFile([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { Stop-Usage "No file at '$Path'." }
    return (ConvertTo-PkHashtable ([System.IO.File]::ReadAllText($Path, (New-Object System.Text.UTF8Encoding($false))) | ConvertFrom-Json))
}

$configPath = Resolve-ConfigPath

try {
    if ($Command -eq 'init') {
        if (Test-Path -LiteralPath $configPath -PathType Leaf) { Write-Output "Already set up: $configPath"; exit 0 }
        $root = $Vault
        if (-not $root) { $root = Get-VaultRoot }
        if (-not $root) { $root = Split-Path -Parent (Split-Path -Parent $configPath) }
        $folder = $DailyNotesFolder
        if (-not $folder) { $folder = Get-PluginOption -Key 'daily_notes_folder' -Default 'Daily Notes' }
        $cfg = New-PkConfig -PersonalVault $root -DailyFolder $folder
        Save-PkConfig $cfg $configPath
        [void](Add-PkLedgerLine $cfg 'created' 'daily-notes' @{ by = (Get-PkUser $By); detail = 'state active (init)' })
        Write-Output "Set up: $configPath, with one active promise (daily-notes) and the ledger at $($cfg.ledger)."
        exit 0
    }

    $cfg = Read-PkConfig $configPath

    switch ($Command) {
        'list' {
            foreach ($p in (Get-PkList $cfg.promises)) {
                $b = if ([string]$p.bundle) { " [bundle $($p.bundle)]" } else { '' }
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
        }
        'set-state' {
            $p = Set-PkState $cfg $Id $State $By $Reason
            Save-PkConfig $cfg $configPath
            Write-Output "$($p.id) is now $($p.state)."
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
