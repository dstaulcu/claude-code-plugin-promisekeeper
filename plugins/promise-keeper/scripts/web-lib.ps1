# Promise Keeper's local page: a small web server that `promises.ps1 serve` starts. It listens
# on the loopback address only, so nothing outside this computer can reach it, and every
# change goes through the same functions the commands use (board-lib.ps1), so the page and a
# Claude Code session see and keep the same tasks. Dot-sourced by promises.ps1 after
# promise-lib.ps1 and board-lib.ps1. Windows PowerShell 5.1, ASCII only.

$script:PkWebMaxHead = 32768
$script:PkWebMaxBody = 65536

function New-PkWebToken {
    # A fresh random key per run. The page gets it in its address; every API call must send it.
    $b = New-Object byte[] 24
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($b)
    $rng.Dispose()
    return (([BitConverter]::ToString($b)) -replace '-', '').ToLowerInvariant()
}

function Read-PkWebRequest {
    # Reads one HTTP request: method, path, headers (lower-case names) and body text.
    # Returns $null when the client sent nothing, or an object with Error set when it is too big.
    param([System.IO.Stream]$Stream)
    $buf = New-Object byte[] 8192
    $ms = New-Object System.IO.MemoryStream
    $headEnd = -1
    while ($headEnd -lt 0) {
        $n = $Stream.Read($buf, 0, $buf.Length)
        if ($n -le 0) { return $null }
        $ms.Write($buf, 0, $n)
        if ($ms.Length -gt $script:PkWebMaxHead + $script:PkWebMaxBody) { return [pscustomobject]@{ Error = 413 } }
        # One character per byte, so the index is a byte offset.
        $headEnd = [Text.Encoding]::ASCII.GetString($ms.ToArray()).IndexOf("`r`n`r`n")
        if ($headEnd -lt 0 -and $ms.Length -gt $script:PkWebMaxHead) { return [pscustomobject]@{ Error = 413 } }
    }
    $data = $ms.ToArray()
    $lines = [Text.Encoding]::ASCII.GetString($data, 0, $headEnd) -split "`r`n"
    $first = $lines[0] -split ' '
    if ($first.Count -lt 3) { return [pscustomobject]@{ Error = 400 } }
    $headers = @{}
    foreach ($l in ($lines | Select-Object -Skip 1)) {
        $i = $l.IndexOf(':')
        if ($i -gt 0) { $headers[$l.Substring(0, $i).Trim().ToLowerInvariant()] = $l.Substring($i + 1).Trim() }
    }
    $len = 0
    if ($headers.ContainsKey('content-length') -and -not [int]::TryParse($headers['content-length'], [ref]$len)) { return [pscustomobject]@{ Error = 400 } }
    if ($len -lt 0 -or $len -gt $script:PkWebMaxBody) { return [pscustomobject]@{ Error = 413 } }
    $body = New-Object System.IO.MemoryStream
    $start = $headEnd + 4
    if ($data.Length -gt $start) { $body.Write($data, $start, [Math]::Min($data.Length - $start, $len)) }
    while ($body.Length -lt $len) {
        $n = $Stream.Read($buf, 0, [Math]::Min($buf.Length, $len - $body.Length))
        if ($n -le 0) { break }
        $body.Write($buf, 0, $n)
    }
    $path = $first[1]
    $q = $path.IndexOf('?')
    if ($q -ge 0) { $path = $path.Substring(0, $q) }
    return [pscustomobject]@{
        Error   = 0
        Method  = $first[0].ToUpperInvariant()
        Path    = $path
        Headers = $headers
        Body    = (New-Object System.Text.UTF8Encoding($false)).GetString($body.ToArray())
    }
}

function Send-PkWebResponse {
    param([System.IO.Stream]$Stream, [int]$Code, [string]$Type, [string]$Body)
    $reason = switch ($Code) {
        200 { 'OK' } 400 { 'Bad Request' } 401 { 'Unauthorized' } 403 { 'Forbidden' } 404 { 'Not Found' }
        405 { 'Method Not Allowed' } 413 { 'Payload Too Large' } default { 'Internal Server Error' }
    }
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Body)
    $head = "HTTP/1.1 $Code $reason`r`n" +
        "Content-Type: $Type`r`n" +
        "Content-Length: $($bytes.Length)`r`n" +
        "Cache-Control: no-store`r`n" +
        "X-Content-Type-Options: nosniff`r`n" +
        "Referrer-Policy: no-referrer`r`n" +
        "Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'`r`n" +
        "Connection: close`r`n`r`n"
    $h = [Text.Encoding]::ASCII.GetBytes($head)
    $Stream.Write($h, 0, $h.Length)
    $Stream.Write($bytes, 0, $bytes.Length)
    $Stream.Flush()
}

function ConvertTo-PkWebJson {
    param($Value)
    return (ConvertTo-Json -InputObject $Value -Depth 8 -Compress)
}

function Get-PkWebState {
    # Everything the page shows, read fresh from the promises file on every call.
    param([string]$ConfigPath)
    $cfg = Read-PkConfig $ConfigPath
    $now = Get-PkNow
    $day = $now.DateTime.ToString('yyyy-MM-dd')
    $today = [datetime]::ParseExact($day, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $rows = Get-PkReport $cfg $day
    $tasks = Get-PkTaskRows -Config $cfg -ReportRows $rows -Today $today
    $channels = @()
    foreach ($c in (Get-PkList $cfg.channels)) {
        $n = Get-PkChannelCounts $cfg ([string]$c.id) $rows $tasks
        $channels += [ordered]@{ id = [string]$c.id; title = [string]$c.title; group = [string]$c.group; topic = [string]$c.topic; state = [string]$c.state; promises = $n.Promises; missed = $n.Missed; open = $n.Open; ready = $n.Ready }
    }
    $groups = @((Get-PkList $cfg.groups) | ForEach-Object { [ordered]@{ id = [string]$_.id; title = [string]$_.title } })
    $promises = @($rows | Where-Object { $_.State -eq 'active' } | ForEach-Object {
            $p = Get-PkPromise $cfg $_.Id
            [ordered]@{ id = $_.Id; description = $_.Description; status = $_.Status; channel = $(if ($p -and [string]$p.channel) { [string]$p.channel } else { 'main' }) }
        })
    $taskList = @($tasks | ForEach-Object {
            [ordered]@{ id = $_.Id; title = $_.Title; channel = $_.Channel; state = $_.State; promise = $_.Promise; promiseStatus = $_.PromiseStatus; due = $_.Due; overdue = $_.Overdue; waitingOn = $_.WaitingOn; note = $_.Note; updatedAt = $_.UpdatedAt }
        })
    return [ordered]@{ day = $day; user = (Get-PkUser ''); channels = $channels; groups = $groups; tasks = $taskList; promises = $promises }
}

function Invoke-PkWebChange {
    # One change from the page, through the same functions as the commands. Returns a line
    # that says what changed.
    param([string]$ConfigPath, [string]$Action, $In)
    $cfg = Read-PkConfig $ConfigPath
    $s = { param($k) if ($In -and $In.Contains($k) -and $null -ne $In[$k]) { ([string]$In[$k]).Trim() } else { '' } }
    $msg = ''
    switch ($Action) {
        'task-add' {
            $t = Add-PkTask $cfg (& $s 'title') (& $s 'channel') (& $s 'promise') (& $s 'due') (& $s 'note') (& $s 'state') (& $s 'waitingOn') ''
            $msg = "Added $($t.id): $($t.title)."
        }
        'task-set' {
            $r = Set-PkTask $cfg (& $s 'id') (& $s 'state') (& $s 'note') (& $s 'waitingOn') (& $s 'due') (& $s 'promise') (& $s 'title') ''
            $msg = "$($r.Task.id) is $($r.Task.state)."
            if ($r.MadeDue) { $msg += " $($r.MadeDue) is now due; the next Claude Code session keeps it." }
        }
        'move' {
            $r = Move-PkItem $cfg (& $s 'id') (& $s 'channel') ''
            $msg = "Moved $($r.Id) to $($r.To)."
        }
        'channel-add' {
            $c = Add-PkChannel $cfg '' (& $s 'title') (& $s 'group') (& $s 'topic') ''
            $msg = "Added channel $($c.title)."
        }
        'group-add' {
            $g = Add-PkGroup $cfg '' (& $s 'title') ''
            $msg = "Added group $($g.title)."
        }
        default { throw "Unknown action '$Action'." }
    }
    Save-PkConfig $cfg $ConfigPath
    if ($cfg.board.enabled -eq $true) { [void](Write-PkBoard $cfg '') }
    return $msg
}

function Invoke-PkWebRequest {
    # Decides the answer to one request. Returns Code, Type, Body and Stop.
    param($Request, [string]$ConfigPath, [string]$Token, [int]$Port, [string]$PageFile)
    $json = 'application/json; charset=utf-8'
    $answer = { param($c, $t, $b, $stop) [pscustomobject]@{ Code = $c; Type = $t; Body = $b; Stop = [bool]$stop } }
    if ($Request.Error) { return (& $answer $Request.Error $json '{"error":"Bad request."}' $false) }
    # Only this computer's own names for the server: refuses pages that rename another site
    # to the loopback address (DNS rebinding).
    $hostOk = @("127.0.0.1:$Port", "localhost:$Port") -contains ([string]$Request.Headers['host']).ToLowerInvariant()
    if (-not $hostOk) { return (& $answer 403 $json '{"error":"Wrong host."}' $false) }
    $path = $Request.Path
    if ($path -eq '/' -or $path -eq '/index.html') {
        if ($Request.Method -ne 'GET') { return (& $answer 405 $json '{"error":"Use GET."}' $false) }
        return (& $answer 200 'text/html; charset=utf-8' ([IO.File]::ReadAllText($PageFile)) $false)
    }
    if (-not $path.StartsWith('/api/')) { return (& $answer 404 $json '{"error":"Not found."}' $false) }
    $origin = [string]$Request.Headers['origin']
    if ($origin -and @("http://127.0.0.1:$Port", "http://localhost:$Port") -notcontains $origin.ToLowerInvariant()) {
        return (& $answer 403 $json '{"error":"Wrong origin."}' $false)
    }
    if ([string]$Request.Headers['x-pk-token'] -cne $Token) { return (& $answer 401 $json '{"error":"Open the page from the address the serve command printed."}' $false) }
    $action = $path.Substring(5)
    try {
        if ($action -eq 'state') {
            if ($Request.Method -ne 'GET') { return (& $answer 405 $json '{"error":"Use GET."}' $false) }
            return (& $answer 200 $json (ConvertTo-PkWebJson (Get-PkWebState $ConfigPath)) $false)
        }
        if ($Request.Method -ne 'POST') { return (& $answer 405 $json '{"error":"Use POST."}' $false) }
        if ($action -eq 'stop') { return (& $answer 200 $json '{"message":"Stopped. You can close this tab."}' $true) }
        $in = $null
        if ($Request.Body) { $in = ConvertTo-PkHashtable ($Request.Body | ConvertFrom-Json) }
        if ($null -ne $in -and -not ($in -is [System.Collections.IDictionary])) { throw 'Send one JSON object.' }
        $msg = Invoke-PkWebChange $ConfigPath $action $in
        return (& $answer 200 $json (ConvertTo-PkWebJson ([ordered]@{ message = $msg })) $false)
    } catch {
        return (& $answer 400 $json (ConvertTo-PkWebJson ([ordered]@{ error = $_.Exception.Message })) $false)
    }
}

function Start-PkWebServer {
    # Serves the page until the user presses Stop on it or Ctrl+C in the window.
    param([string]$ConfigPath, [int]$Port, [switch]$NoOpen, [string]$PageFile)
    if ($Port -lt 1024 -or $Port -gt 65535) { throw 'serve -Port must be between 1024 and 65535.' }
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
    try { $listener.Start() } catch { throw "Port $Port is in use. Pick another with -Port." }
    $token = New-PkWebToken
    $url = "http://127.0.0.1:$Port/?key=$token"
    [Console]::Out.WriteLine("Promise Keeper page: $url")
    [Console]::Out.WriteLine('Only this computer can open it. Press Stop on the page, or Ctrl+C here, to stop.')
    [Console]::Out.Flush()
    if (-not $NoOpen) { try { Start-Process $url } catch { } }
    $stop = $false
    try {
        while (-not $stop) {
            if (-not $listener.Pending()) { Start-Sleep -Milliseconds 100; continue }
            $client = $listener.AcceptTcpClient()
            try {
                $stream = $client.GetStream()
                $stream.ReadTimeout = 2000
                $stream.WriteTimeout = 2000
                $req = Read-PkWebRequest $stream
                if ($req) {
                    $res = Invoke-PkWebRequest $req $ConfigPath $token $Port $PageFile
                    Send-PkWebResponse $stream $res.Code $res.Type $res.Body
                    if ($res.Stop) { $stop = $true }
                }
            } catch {
                # A client that hangs up, or opens a connection and sends nothing (browsers do,
                # to save time later), ends only its own request after the short timeout.
            } finally {
                $client.Close()
            }
        }
    } finally {
        $listener.Stop()
    }
    [Console]::Out.WriteLine('Stopped.')
    [Console]::Out.Flush()
}
