# Security Cases DB - local launcher
# Opens the program in its own window (Edge/Chrome app mode) and stores all data in cases-data.json (same folder).
# When the program window is closed, this launcher stops by itself.
param([int]$Port = 8765)
$ErrorActionPreference = 'Stop'
$Root    = Split-Path -Parent $MyInvocation.MyCommand.Path
$Html    = Join-Path $Root 'security-cases-db.html'
$Data    = Join-Path $Root 'cases-data.json'
$Backups = Join-Path $Root 'backups'
$LogFile = Join-Path $Root 'launcher.log'
$Url     = "http://localhost:$Port/"
$Utf8    = New-Object System.Text.UTF8Encoding($false)
$BrowserProfile = Join-Path $env:LOCALAPPDATA 'SecurityCasesDB\browser'

function Log([string]$msg) {
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $msg
    try { Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 } catch {}
    Write-Host "  $msg"
}

function Find-Browser {
    $paths = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
        "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
    )
    foreach ($p in $paths) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}

function Open-App {
    $b = Find-Browser
    if ($b) {
        $bargs = @("--app=$Url", "--user-data-dir=`"$BrowserProfile`"", '--no-first-run', '--no-default-browser-check', '--window-size=1400,900')
        return Start-Process -FilePath $b -ArgumentList $bargs -PassThru
    }
    Start-Process $Url
    return $null
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($Url)
try { $listener.Start() }
catch {
    # Already running: just bring up the program window again.
    Open-App | Out-Null
    exit
}

$Host.UI.RawUI.WindowTitle = 'Security Cases DB'
Log "started  page=$Url  data=$Data"

function Send($res, [byte[]]$bytes, [string]$type, [int]$code = 200, [string]$cache = 'no-store') {
    $res.StatusCode = $code
    $res.ContentType = $type
    $res.Headers.Add('Cache-Control', $cache)
    $res.ContentLength64 = $bytes.Length
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
}

function Handle($ctx) {
    $req = $ctx.Request
    $res = $ctx.Response
    try {
        $path = $req.Url.AbsolutePath
        if ($path -eq '/api/ping') {
            Send $res ($Utf8.GetBytes('{"ok":true}')) 'application/json'
        }
        elseif ($path -eq '/api/data' -and $req.HttpMethod -eq 'GET') {
            if (Test-Path -LiteralPath $Data) { $bytes = [System.IO.File]::ReadAllBytes($Data) }
            else { $bytes = $Utf8.GetBytes('{}') }
            Send $res $bytes 'application/json; charset=utf-8'
        }
        elseif ($path -eq '/api/data' -and $req.HttpMethod -eq 'PUT') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd()
            $reader.Close()
            if (-not $body.StartsWith('{') -or -not $body.Contains('"SecurityCasesDB"')) {
                Send $res ($Utf8.GetBytes('{"ok":false,"error":"invalid data"}')) 'application/json' 400
                return
            }
            # one backup per day (copy of the file as it was before the first save of the day)
            if (Test-Path -LiteralPath $Data) {
                if (-not (Test-Path -LiteralPath $Backups)) { New-Item -ItemType Directory -Path $Backups | Out-Null }
                $bk = Join-Path $Backups ('cases-data_' + (Get-Date -Format 'yyyy-MM-dd') + '.json')
                if (-not (Test-Path -LiteralPath $bk)) { Copy-Item -LiteralPath $Data -Destination $bk }
            }
            # safe write: temp file, then replace (previous version kept as .bak)
            $tmp = "$Data.tmp"
            [System.IO.File]::WriteAllText($tmp, $body, $Utf8)
            if (Test-Path -LiteralPath $Data) { [System.IO.File]::Replace($tmp, $Data, "$Data.bak") }
            else { [System.IO.File]::Move($tmp, $Data) }
            Write-Host ('  saved ' + (Get-Date -Format 'HH:mm:ss'))
            Send $res ($Utf8.GetBytes('{"ok":true}')) 'application/json'
        }
        elseif ($path -eq '/' -or $path -eq '/index.html' -or $path -eq '/security-cases-db.html') {
            Send $res ([System.IO.File]::ReadAllBytes($Html)) 'text/html; charset=utf-8'
        }
        elseif ($path -eq '/app.ico' -or $path -eq '/favicon.ico') {
            Send $res ([System.IO.File]::ReadAllBytes((Join-Path $Root 'app.ico'))) 'image/x-icon' 200 'public, max-age=604800'
        }
        elseif ($path -match '^/lib/[A-Za-z0-9._/-]+$' -and $path -notmatch '\.\.') {
            $file = Join-Path $Root ($path.TrimStart('/').Replace('/', '\'))
            if (Test-Path -LiteralPath $file -PathType Leaf) {
                $ext = [System.IO.Path]::GetExtension($file).ToLower()
                $type = switch ($ext) { '.js' {'application/javascript; charset=utf-8'} '.css' {'text/css; charset=utf-8'} '.png' {'image/png'} '.woff2' {'font/woff2'} '.jpg' {'image/jpeg'} default {'application/octet-stream'} }
                Send $res ([System.IO.File]::ReadAllBytes($file)) $type 200 'public, max-age=604800'
            }
            else { Send $res ($Utf8.GetBytes('not found')) 'text/plain' 404 }
        }
        else {
            Send $res ($Utf8.GetBytes('not found')) 'text/plain' 404
        }
    }
    catch {
        Log ('error: ' + $_.Exception.Message)
        try { Send $res ($Utf8.GetBytes('{"ok":false,"error":"server error"}')) 'application/json' 500 } catch {}
    }
    finally { try { $res.Close() } catch {} }
}

$app = Open-App
if (-not $app) { Log 'Edge/Chrome not found: opened in default browser. Close this window to stop.' }

# serve requests; stop when the program window is closed
# (the page sends a heartbeat; if nothing arrives for 2 minutes the launcher also stops)
$pending = $listener.GetContextAsync()
$closedAt = $null
$lastSeen = Get-Date
while ($listener.IsListening) {
    if ($pending.Wait(500)) {
        $ctx = $pending.Result
        $pending = $listener.GetContextAsync()
        Handle $ctx
        $closedAt = $null
        $lastSeen = Get-Date
    }
    elseif (((Get-Date) - $lastSeen).TotalSeconds -ge 120) { break }
    elseif ($app -and $app.HasExited) {
        # small grace period so a last save can still arrive
        if (-not $closedAt) { $closedAt = Get-Date }
        elseif (((Get-Date) - $closedAt).TotalSeconds -ge 3) { break }
    }
}
try { $listener.Stop(); $listener.Close() } catch {}
Log 'stopped (program window closed)'
