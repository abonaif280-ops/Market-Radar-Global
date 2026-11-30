# Security Cases DB - local launcher
# Serves security-cases-db.html on http://localhost:8765 and stores all data in cases-data.json (same folder).
param([int]$Port = 8765)
$ErrorActionPreference = 'Stop'
$Root    = Split-Path -Parent $MyInvocation.MyCommand.Path
$Html    = Join-Path $Root 'security-cases-db.html'
$Data    = Join-Path $Root 'cases-data.json'
$Backups = Join-Path $Root 'backups'
$Url     = "http://localhost:$Port/"
$Utf8    = New-Object System.Text.UTF8Encoding($false)

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($Url)
try { $listener.Start() }
catch {
    # Already running (second double-click): just open the page.
    Start-Process $Url
    exit
}

$Host.UI.RawUI.WindowTitle = 'Security Cases DB - keep this window open'
Write-Host ''
Write-Host '  Security Cases DB is running.' -ForegroundColor Green
Write-Host "  Page : $Url"
Write-Host "  Data : $Data"
Write-Host '  Keep this window open while you work. Close it to stop.' -ForegroundColor Yellow
Write-Host ''
Start-Process $Url

function Send($res, [byte[]]$bytes, [string]$type, [int]$code = 200, [string]$cache = 'no-store') {
    $res.StatusCode = $code
    $res.ContentType = $type
    $res.Headers.Add('Cache-Control', $cache)
    $res.ContentLength64 = $bytes.Length
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
}

while ($listener.IsListening) {
    $ctx = $listener.GetContext()
    $req = $ctx.Request
    $res = $ctx.Response
    try {
        $path = $req.Url.AbsolutePath
        if ($path -eq '/api/data' -and $req.HttpMethod -eq 'GET') {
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
                continue
            }
            # one backup per day (copy of the file as it was before the first save of the day)
            if (Test-Path -LiteralPath $Data) {
                if (-not (Test-Path -LiteralPath $Backups)) { New-Item -ItemType Directory -Path $Backups | Out-Null }
                $bk = Join-Path $Backups ('cases-data_' + (Get-Date -Format 'yyyy-MM-dd') + '.json')
                if (-not (Test-Path -LiteralPath $bk)) { Copy-Item -LiteralPath $Data -Destination $bk }
            }
            # safe write: temp file, then replace
            $tmp = "$Data.tmp"
            [System.IO.File]::WriteAllText($tmp, $body, $Utf8)
            if (Test-Path -LiteralPath $Data) {
                # keep previous version as .bak (Windows PowerShell 5.1 cannot pass $null here)
                [System.IO.File]::Replace($tmp, $Data, "$Data.bak")
            }
            else { [System.IO.File]::Move($tmp, $Data) }
            Write-Host ('  saved ' + (Get-Date -Format 'HH:mm:ss'))
            Send $res ($Utf8.GetBytes('{"ok":true}')) 'application/json'
        }
        elseif ($path -eq '/' -or $path -eq '/index.html' -or $path -eq '/security-cases-db.html') {
            Send $res ([System.IO.File]::ReadAllBytes($Html)) 'text/html; charset=utf-8'
        }
        elseif ($path -match '^/lib/[A-Za-z0-9._/-]+$' -and $path -notmatch '\.\.') {
            # local libraries (maps, charts, Excel) - no internet needed for them
            $file = Join-Path $Root ($path.TrimStart('/').Replace('/', '\'))
            if (Test-Path -LiteralPath $file -PathType Leaf) {
                $ext = [System.IO.Path]::GetExtension($file).ToLower()
                $type = switch ($ext) { '.js' {'application/javascript; charset=utf-8'} '.css' {'text/css; charset=utf-8'} '.png' {'image/png'} default {'application/octet-stream'} }
                Send $res ([System.IO.File]::ReadAllBytes($file)) $type 200 'public, max-age=604800'
            }
            else { Send $res ($Utf8.GetBytes('not found')) 'text/plain' 404 }
        }
        else {
            Send $res ($Utf8.GetBytes('not found')) 'text/plain' 404
        }
    }
    catch {
        Write-Host ('  error: ' + $_.Exception.Message) -ForegroundColor Red
        try { Send $res ($Utf8.GetBytes('{"ok":false,"error":"server error"}')) 'application/json' 500 } catch {}
    }
    finally { $res.Close() }
}
