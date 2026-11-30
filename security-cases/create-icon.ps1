# Creates the "Security Cases DB" icon on the Desktop and in the Start menu.
# The icon starts the program in its own window, with no black console window.
$Root   = Split-Path -Parent $MyInvocation.MyCommand.Path
$Ps     = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$Server = Join-Path $Root 'server.ps1'
$Icon   = Join-Path $Root 'app.ico'
$Shell  = New-Object -ComObject WScript.Shell

$targets = @(
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Security Cases DB.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'Security Cases DB.lnk')
)
foreach ($t in $targets) {
    $lnk = $Shell.CreateShortcut($t)
    $lnk.TargetPath       = $Ps
    $lnk.Arguments        = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Server`""
    $lnk.WorkingDirectory = $Root
    $lnk.IconLocation     = "$Icon,0"
    $lnk.WindowStyle      = 7
    $lnk.Description      = 'Security Cases Database'
    $lnk.Save()
    Write-Host "Created: $t" -ForegroundColor Green
}
Write-Host ''
Write-Host 'Done. Use the "Security Cases DB" icon on your Desktop.' -ForegroundColor Yellow
Write-Host 'If you move this folder, run Create-Desktop-Icon.bat again.'
Start-Sleep -Seconds 4
