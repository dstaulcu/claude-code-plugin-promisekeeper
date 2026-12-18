# Promise Keeper: read an existing vault's layout (daily notes, templates, tags, tools) so
# setup can pre-fill what is already there and ask only about the gaps, and list every tag
# the vault knows (registry core, registry teams, local pages, tags used in notes).
# Read-only: nothing here writes to the vault.
# Dot-sourced by promise-lib.ps1. Windows PowerShell 5.1 compatible, ASCII-only.

$script:PkSkipFolders = @('.obsidian', '.git', '.trash', '.github', 'node_modules')
$script:PkTagRegex = '(?<![\w/#&])#([A-Za-z0-9][A-Za-z0-9_-]*/[A-Za-z0-9][A-Za-z0-9_/-]*)'

function Get-PkVaultFiles {
    # Markdown files under $Root, newest structure first, skipping hidden and noise folders and
    # links (junctions or symlinks), capped at $Max so a huge vault stays fast.
    param([string]$Root, [int]$Max = 20000)
    $out = New-Object System.Collections.Generic.List[System.IO.FileInfo]
    if (-not $Root -or -not (Test-Path -LiteralPath $Root -PathType Container)) { return , $out }
    $stack = New-Object System.Collections.Generic.Stack[System.IO.DirectoryInfo]
    $stack.Push((New-Object System.IO.DirectoryInfo($Root)))
    while ($stack.Count -gt 0 -and $out.Count -lt $Max) {
        $dir = $stack.Pop()
        try { $files = $dir.GetFiles('*.md') } catch { $files = @() }
        foreach ($f in $files) { if ($out.Count -lt $Max) { $out.Add($f) } }
        try { $subs = $dir.GetDirectories() } catch { $subs = @() }
        foreach ($d in $subs) {
            if ($d.Name.StartsWith('.') -or ($script:PkSkipFolders -contains $d.Name)) { continue }
            if (($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            $stack.Push($d)
        }
    }
    return , $out
}

function Get-PkVaultRelative {
    # $Path relative to $Root, with forward slashes. File objects carry the long form of a
    # path (.NET expands 8.3 names such as RUNNER~1), so the root is tried as given and in
    # its full form.
    param([string]$Root, [string]$Path)
    $roots = @($Root.TrimEnd('\', '/'))
    try { $roots += [System.IO.Path]::GetFullPath($Root).TrimEnd('\', '/') } catch { }
    foreach ($r in $roots) {
        if (-not $r) { continue }
        if ($Path.TrimEnd('\', '/').Length -eq $r.Length -and $Path.StartsWith($r, [StringComparison]::OrdinalIgnoreCase)) { return '' }
        if ($Path.Length -gt $r.Length -and $Path.StartsWith($r, [StringComparison]::OrdinalIgnoreCase) -and '\/'.Contains([string]$Path[$r.Length])) {
            return $Path.Substring($r.Length).TrimStart('\', '/').Replace('\', '/')
        }
    }
    return $Path.Replace('\', '/')
}

function Read-PkFrontMatter {
    # "key: value" lines of a note's frontmatter, plus list values (tags, aliases) as arrays.
    param([string]$Path)
    $result = @{}
    try { $lines = @(Get-Content -LiteralPath $Path -TotalCount 60 -Encoding UTF8 -ErrorAction Stop) } catch { return $result }
    if ($lines.Count -eq 0 -or ([string]$lines[0]).Trim().TrimStart([char]0xFEFF) -ne '---') { return $result }
    $listKey = $null
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $l = [string]$lines[$i]
        if ($l.Trim() -eq '---') { break }
        if ($listKey -and $l -match '^\s*-\s*(.+)$') {
            $result[$listKey] = @($result[$listKey]) + @($Matches[1].Trim().Trim('"', "'"))
            continue
        }
        $listKey = $null
        if ($l -match '^([A-Za-z_][A-Za-z0-9_-]*):\s*(.*)$') {
            $k = $Matches[1].ToLowerInvariant()
            $v = $Matches[2].Trim()
            if ($v -eq '') { $result[$k] = @(); $listKey = $k }
            elseif ($v.StartsWith('[') -and $v.EndsWith(']')) {
                $result[$k] = @($v.Trim('[', ']').Split(',') | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ })
            } else { $result[$k] = $v.Trim('"', "'") }
        }
    }
    return $result
}

function Read-PkObsidianSetting {
    # One of Obsidian's own settings files in .obsidian (daily-notes.json, templates.json), or $null.
    param([string]$Vault, [string]$Name)
    $p = Join-Path (Join-Path $Vault '.obsidian') $Name
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $null }
    try { return ([System.IO.File]::ReadAllText($p, $script:PkUtf8) | ConvertFrom-Json) } catch { return $null }
}

function Get-PkTagsRoot {
    # The tags folder (vault-relative): the parent of the proposed tags folder setting when it
    # has one (Tags/_local -> Tags), else the top folder that holds the most tag pages.
    # -NoScan (for hooks, which must stay fast) skips the walk: the setting, else Tags, else ''.
    param([string]$Vault, [string]$ProposedFolder = '', $Files = $null, [switch]$NoScan)
    $p = ([string]$ProposedFolder).Replace('\', '/').Trim('/')
    if ($p -and $p.Contains('/') -and -not ($p -match '^[A-Za-z]:/')) {
        $top = $p.Split('/')[0]
        if (Test-Path -LiteralPath (Join-Path $Vault $top) -PathType Container) { return $top }
    }
    if ($NoScan) { if (Test-Path -LiteralPath (Join-Path $Vault 'Tags') -PathType Container) { return 'Tags' }; return '' }
    if (-not $Files) { $Files = Get-PkVaultFiles $Vault }
    $counts = @{}
    foreach ($f in $Files) {
        $rel = Get-PkVaultRelative $Vault $f.FullName
        if (-not $rel.Contains('/')) { continue }
        $fm = Read-PkFrontMatter $f.FullName
        if (-not $fm.ContainsKey('tag')) { continue }
        $top = $rel.Split('/')[0]
        $counts[$top] = 1 + [int]$counts[$top]
    }
    if ($counts.Count -eq 0) { if (Test-Path -LiteralPath (Join-Path $Vault 'Tags') -PathType Container) { return 'Tags' }; return '' }
    return (@($counts.GetEnumerator() | Sort-Object -Property Value -Descending)[0].Key)
}

function Add-PkTagEntry {
    param([hashtable]$Index, [string]$Tag, [string]$Source, [string]$Page = '', [string]$Status = '', [string]$ReplacedBy = '')
    $t = $Tag.Trim().TrimStart('#').ToLowerInvariant()
    if (-not $t -or -not $t.Contains('/')) { return }
    if (-not $Index.ContainsKey($t)) {
        $Index[$t] = [ordered]@{ tag = $t; facet = $t.Split('/')[0]; sources = @(); pages = @(); status = ''; replacedBy = '' }
    }
    $e = $Index[$t]
    if (@($e.sources) -notcontains $Source) { $e.sources = @($e.sources) + @($Source) }
    if ($Page -and @($e.pages) -notcontains $Page) { $e.pages = @($e.pages) + @($Page) }
    if ($Status -and -not $e.status) { $e.status = $Status }
    if ($ReplacedBy -and -not $e.replacedBy) { $e.replacedBy = $ReplacedBy }
}

function Get-PkTagIndex {
    # Every tag the vault knows, deduplicated, with where each came from:
    #   core        a registry page under <tags>/core/ (any depth)
    #   team:<name> a registry page under <tags>/<team>/ (it carries glossary_hash)
    #   local       any other page under the tags folder, the proposed folder included
    #   used        (with -IncludeNotes) a #facet/name tag written in a note, with no page
    # Walks the whole tags folder recursively, so team folders and deeper levels are included.
    param([string]$Vault, [string]$TagsRoot = '', [string]$ProposedFolder = '', [switch]$IncludeNotes, [int]$MaxNotes = 5000)
    $index = @{}
    $files = $null
    if (-not $TagsRoot) { $files = Get-PkVaultFiles $Vault; $TagsRoot = Get-PkTagsRoot $Vault $ProposedFolder $files }
    $proposed = ([string]$ProposedFolder).Replace('\', '/').Trim('/').ToLowerInvariant()
    if ($TagsRoot) {
        $tagsPath = Join-Path $Vault $TagsRoot
        foreach ($f in (Get-PkVaultFiles $tagsPath)) {
            $rel = Get-PkVaultRelative $tagsPath $f.FullName
            $segs = $rel.Split('/')
            $fm = Read-PkFrontMatter $f.FullName
            # A tag page names its tag in frontmatter (tag:, or an alias such as "#area/work").
            # Other notes in the folder (facets.md, an index) are not tags.
            $tag = [string]$fm['tag']
            if (-not $tag) { $tag = [string](@($fm['aliases']) | Where-Object { ([string]$_).StartsWith('#') } | Select-Object -First 1) }
            if (-not $tag) { continue }
            $vaultRel = "$TagsRoot/$rel"
            $source = 'local'
            if ($proposed -and $vaultRel.ToLowerInvariant().StartsWith($proposed + '/')) { $source = 'local' }
            elseif ($segs.Count -ge 2 -and $segs[0].ToLowerInvariant() -eq 'core') { $source = 'core' }
            elseif ($segs.Count -ge 3 -and $fm.ContainsKey('glossary_hash')) { $source = 'team:' + $segs[0].ToLowerInvariant() }
            Add-PkTagEntry $index $tag $source $vaultRel ([string]$fm['status']) ([string]$fm['replaced_by'])
        }
    }
    if ($IncludeNotes) {
        if (-not $files) { $files = Get-PkVaultFiles $Vault }
        $tagsPrefix = if ($TagsRoot) { $TagsRoot.ToLowerInvariant() + '/' } else { $null }
        $n = 0
        foreach ($f in $files) {
            $rel = Get-PkVaultRelative $Vault $f.FullName
            if ($tagsPrefix -and $rel.ToLowerInvariant().StartsWith($tagsPrefix)) { continue }
            if (++$n -gt $MaxNotes) { break }
            $fm = Read-PkFrontMatter $f.FullName
            foreach ($t in @(@($fm['tags']) | ForEach-Object { ([string]$_) -split '[\s,]+' })) { if ($t) { $tt = ([string]$t).TrimStart('#'); if (-not $index.ContainsKey($tt.ToLowerInvariant())) { Add-PkTagEntry $index $tt 'used' } } }
            try { $text = [System.IO.File]::ReadAllText($f.FullName, $script:PkUtf8) } catch { continue }
            $inFence = $false
            foreach ($line in ($text -split "`n")) {
                if ($line.TrimStart().StartsWith('```')) { $inFence = -not $inFence; continue }
                if ($inFence) { continue }
                foreach ($m in [regex]::Matches($line, $script:PkTagRegex)) {
                    $tt = $m.Groups[1].Value.TrimEnd('/')
                    if (-not $index.ContainsKey($tt.ToLowerInvariant())) { Add-PkTagEntry $index $tt 'used' }
                }
            }
        }
    }
    return @($index.Values | Sort-Object -Property { $_.tag })
}

function Get-PkTagCounts {
    param($Tags)
    $c = [ordered]@{ total = 0; core = 0; team = 0; local = 0; used = 0 }
    foreach ($t in @($Tags)) {
        $c.total++
        $s = @($t.sources)
        if ($s -contains 'core') { $c.core++ }
        elseif (@($s | Where-Object { ([string]$_).StartsWith('team:') }).Count -gt 0) { $c.team++ }
        elseif ($s -contains 'local') { $c.local++ }
        else { $c.used++ }
    }
    return $c
}

function Format-PkTagIndex {
    param($Tags)
    $out = @()
    $byFacet = @($Tags) | Group-Object -Property { $_.facet } | Sort-Object Name
    foreach ($g in $byFacet) {
        $out += "## $($g.Name)/"
        foreach ($t in $g.Group) {
            $note = ''
            if ($t.status -eq 'deprecated') { $note = ' (deprecated' + $(if ($t.replacedBy) { ", use $($t.replacedBy)" } else { '' }) + ')' }
            $out += "- #$($t.tag)  [$(@($t.sources) -join ', ')]$note"
        }
        $out += ''
    }
    return $out
}

function Find-PkVaultSchema {
    # What the vault already has, so setup asks only about what it cannot find. Each item is
    # @{ value; source; evidence }: source is obsidian-settings (the vault's own .obsidian
    # files), found (inferred from the folders and notes), setting (the plugin setting, which
    # matches the vault) or missing (a gap to ask about). Read-only.
    param([string]$Vault, [string]$DailyNotesSetting = '', [string]$ProposedTagsSetting = '', [string]$ToolsSetting = '')
    $files = Get-PkVaultFiles $Vault
    $result = [ordered]@{ vault = $Vault; scannedNotes = $files.Count }

    # Daily notes: Obsidian's Daily notes core plugin settings first, then the folder that
    # holds the most YYYY-MM-DD.md notes.
    $dn = Read-PkObsidianSetting $Vault 'daily-notes.json'
    $dailyCounts = @{}
    $latest = @{}
    foreach ($f in $files) {
        if ($f.Name -notmatch '^\d{4}-\d{2}-\d{2}\.md$') { continue }
        $folder = Get-PkVaultRelative $Vault $f.DirectoryName
        $dailyCounts[$folder] = 1 + [int]$dailyCounts[$folder]
        $d = $f.BaseName
        if (-not $latest[$folder] -or $d -gt $latest[$folder]) { $latest[$folder] = $d }
    }
    $dailyFound = $null
    if ($dailyCounts.Count -gt 0) {
        $top = @($dailyCounts.GetEnumerator() | Sort-Object -Property Value -Descending)[0]
        $dailyFound = [ordered]@{ value = [string]$top.Key; source = 'found'; evidence = "$($top.Value) notes named YYYY-MM-DD.md, newest $($latest[$top.Key])" }
    }
    if ($dn -and [string]$dn.folder) {
        $fmt = [string]$dn.format
        $ev = 'Obsidian Daily notes settings'
        if ($fmt -and $fmt -ne 'YYYY-MM-DD') { $ev += "; its date format is $fmt, but Promise Keeper names daily notes YYYY-MM-DD" }
        $result.dailyNotesFolder = [ordered]@{ value = ([string]$dn.folder).Trim('/'); source = 'obsidian-settings'; evidence = $ev }
        if ([string]$dn.template) { $result.dailyNoteTemplate = [ordered]@{ value = [string]$dn.template; source = 'obsidian-settings'; evidence = 'Obsidian Daily notes settings' } }
    } elseif ($dailyFound) { $result.dailyNotesFolder = $dailyFound }
    elseif ($DailyNotesSetting -and (Test-Path -LiteralPath (Join-Path $Vault $DailyNotesSetting) -PathType Container)) {
        $result.dailyNotesFolder = [ordered]@{ value = $DailyNotesSetting; source = 'setting'; evidence = 'the folder exists' }
    } else { $result.dailyNotesFolder = [ordered]@{ value = ''; source = 'missing'; evidence = 'no YYYY-MM-DD.md notes and no Obsidian Daily notes settings' } }

    # Templates: Obsidian's Templates core plugin setting, then a folder named Templates.
    $tp = Read-PkObsidianSetting $Vault 'templates.json'
    if ($tp -and [string]$tp.folder) { $result.templatesFolder = [ordered]@{ value = ([string]$tp.folder).Trim('/'); source = 'obsidian-settings'; evidence = 'Obsidian Templates settings' } }
    else {
        $tdir = @($files | ForEach-Object { Get-PkVaultRelative $Vault $_.DirectoryName } | Where-Object { ($_ -split '/')[-1] -match '^(\d+[-_. ]*)?templates?$' } | Group-Object | Sort-Object Count -Descending)
        if ($tdir.Count -gt 0) { $result.templatesFolder = [ordered]@{ value = $tdir[0].Name; source = 'found'; evidence = "$($tdir[0].Count) notes" } }
        else { $result.templatesFolder = [ordered]@{ value = ''; source = 'missing'; evidence = 'no Templates folder' } }
    }
    if (-not $result.Contains('dailyNoteTemplate') -and $result.templatesFolder.value) {
        $dt = @($files | Where-Object { (Get-PkVaultRelative $Vault $_.FullName) -like "$($result.templatesFolder.value)/*" -and $_.BaseName -match '^daily' } | Select-Object -First 1)
        if ($dt.Count -gt 0) { $result.dailyNoteTemplate = [ordered]@{ value = (Get-PkVaultRelative $Vault $dt[0].FullName); source = 'found'; evidence = 'a daily template in the templates folder' } }
    }

    # Tags: the folder that holds tag pages, its registry parts and the proposed folder.
    $tagsRoot = Get-PkTagsRoot $Vault $ProposedTagsSetting $files
    if ($tagsRoot) {
        $tags = Get-PkTagIndex $Vault $tagsRoot $ProposedTagsSetting
        $c = Get-PkTagCounts $tags
        $result.tagsFolder = [ordered]@{ value = $tagsRoot; source = 'found'; evidence = "$($c.total) tag pages (core $($c.core), team $($c.team), local $($c.local))" }
        $teams = @($tags | ForEach-Object { @($_.sources) } | Where-Object { ([string]$_).StartsWith('team:') } | ForEach-Object { ([string]$_).Substring(5) } | Sort-Object -Unique)
        $result.registryTeams = $teams
        $prop = ([string]$ProposedTagsSetting).Replace('\', '/').Trim('/')
        if ($prop -and (Test-Path -LiteralPath (Join-Path $Vault $prop) -PathType Container)) {
            $result.proposedTagsFolder = [ordered]@{ value = $prop; source = 'setting'; evidence = 'the folder exists' }
        } else {
            $local = @(Get-ChildItem -LiteralPath (Join-Path $Vault $tagsRoot) -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^_?(local|proposed)$' } | Select-Object -First 1)
            if ($local.Count -gt 0) { $result.proposedTagsFolder = [ordered]@{ value = "$tagsRoot/$($local[0].Name)"; source = 'found'; evidence = 'a local tags folder' } }
            else { $result.proposedTagsFolder = [ordered]@{ value = "$tagsRoot/_local"; source = 'missing'; evidence = 'no local tags folder yet; Promise Keeper creates it on the first proposed tag' } }
        }
    } else {
        $result.tagsFolder = [ordered]@{ value = ''; source = 'missing'; evidence = 'no tag pages (notes with a tag: key) found' }
        $result.registryTeams = @()
        $result.proposedTagsFolder = [ordered]@{ value = 'Tags/_local'; source = 'missing'; evidence = 'no tags folder' }
    }

    # Tools: a folder that holds <repo>/readme.md pages or Code Projects Index.md.
    $tool = $ToolsSetting.Replace('\', '/').Trim('/')
    if ($tool -and (Test-Path -LiteralPath (Join-Path $Vault $tool) -PathType Container)) { $result.toolsFolder = [ordered]@{ value = $tool; source = 'setting'; evidence = 'the folder exists' } }
    else {
        $idx = @($files | Where-Object { $_.Name -ieq 'Code Projects Index.md' } | Select-Object -First 1)
        # <tools>/<repo>/readme.md: the folder two levels above each readme.
        $tdirs = @($files | Where-Object { $_.Name -ieq 'readme.md' } | ForEach-Object {
                $segs = (Get-PkVaultRelative $Vault $_.FullName).Split('/')
                if ($segs.Count -ge 3) { ($segs[0..($segs.Count - 3)] -join '/') } } | Where-Object { $_ } | Group-Object | Sort-Object Count -Descending)
        if ($idx.Count -gt 0) { $result.toolsFolder = [ordered]@{ value = (Get-PkVaultRelative $Vault $idx[0].DirectoryName); source = 'found'; evidence = 'Code Projects Index.md' } }
        elseif ($tdirs.Count -gt 0 -and $tdirs[0].Count -ge 2) { $result.toolsFolder = [ordered]@{ value = $tdirs[0].Name; source = 'found'; evidence = "$($tdirs[0].Count) repo pages" } }
        else { $result.toolsFolder = [ordered]@{ value = ''; source = 'missing'; evidence = 'no repo pages yet' } }
    }

    $gaps = @()
    foreach ($k in @('dailyNotesFolder', 'templatesFolder', 'tagsFolder', 'toolsFolder')) { if ($result[$k].source -eq 'missing') { $gaps += $k } }
    $result.gaps = $gaps
    return $result
}

function Format-PkVaultSchema {
    param($Schema, [string]$DailyNotesSetting = '', [string]$ProposedTagsSetting = '', [string]$ToolsSetting = '')
    $label = [ordered]@{ dailyNotesFolder = 'Daily notes'; dailyNoteTemplate = 'Daily note template'; templatesFolder = 'Templates'; tagsFolder = 'Tags'; proposedTagsFolder = 'Proposed tags'; toolsFolder = 'Repo pages (Tools)' }
    $out = @("Vault: $($Schema.vault) ($($Schema.scannedNotes) notes read)", '')
    foreach ($k in $label.Keys) {
        if (-not $Schema.Contains($k)) { continue }
        $i = $Schema[$k]
        if ($i.source -eq 'missing') { $out += "- $($label[$k]): not found ($($i.evidence))" }
        else { $out += "- $($label[$k]): $($i.value) ($($i.evidence))" }
    }
    if (@($Schema.registryTeams).Count -gt 0) { $out += "- Registry teams: $(@($Schema.registryTeams) -join ', ')" }
    $settings = @()
    if ($Schema.dailyNotesFolder.value -and $Schema.dailyNotesFolder.value -ne $DailyNotesSetting.Replace('\', '/').Trim('/')) { $settings += "daily_notes_folder = $($Schema.dailyNotesFolder.value)" }
    if ($Schema.proposedTagsFolder.source -ne 'missing' -and $Schema.proposedTagsFolder.value -ne $ProposedTagsSetting.Replace('\', '/').Trim('/')) { $settings += "proposed_tags_folder = $($Schema.proposedTagsFolder.value)" }
    if ($Schema.toolsFolder.value -and $Schema.toolsFolder.value -ne $ToolsSetting.Replace('\', '/').Trim('/')) { $settings += "tools_folder = $($Schema.toolsFolder.value)" }
    $out += ''
    if ($settings.Count -gt 0) { $out += "Settings that differ from this vault (change them in /plugin, promise-keeper): $($settings -join '; ')." }
    else { $out += 'The plugin settings already match this vault.' }
    if (@($Schema.gaps).Count -gt 0) { $out += "Not found, so ask about these only: $(@($Schema.gaps) -join ', ')." }
    else { $out += 'Nothing is missing; no setup questions are needed.' }
    return $out
}
