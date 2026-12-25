# Full run on a throwaway Windows machine: start a station, install the helper
# the way a person would, and wait for both halves to report. For CI only: it
# adds a trusted certificate and a scheduled task.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$env:SB_PASSWORD = 'test password for ci'
$data = Join-Path $env:TEMP 'sbdata'
$env:PATH += ';C:\Program Files\Git\usr\bin;C:\Program Files\Git\mingw64\bin'
python "$root\station\station.py" init --data $data --name localhost
if ($LASTEXITCODE) { throw 'init failed' }
# A real file share, so the helper has a real Y: to connect.
$share = Join-Path $env:TEMP 'sbshare'
[void](New-Item -ItemType Directory -Force $share)
[void](New-SmbShare -Name sbtest -Path $share -FullAccess "$env:COMPUTERNAME\$env:USERNAME")
$c = Get-Content "$data\config.json" -Raw | ConvertFrom-Json
$c.office.drives[0].path = "\\$env:COMPUTERNAME\sbtest"
[IO.File]::WriteAllText("$data\config.json", ($c | ConvertTo-Json -Depth 8))
$st = Start-Process python -ArgumentList "-u `"$root\station\station.py`" run --data `"$data`"" -PassThru -NoNewWindow
Start-Sleep 4
$cfg = Get-Content "$data\config.json" -Raw | ConvertFrom-Json
Set-Content "$env:TEMP\code.py" "import sys; sys.path.insert(0, r'$root\station'); import station; print(station.Station({}, r'$data\station.db').new_code())"
$code = python "$env:TEMP\code.py"

$bad = $false
try { & "$root\agent\Install-SBSupport.ps1" -Station https://localhost:8443 -Code $code -Thumbprint ('0' * 64) } catch { $bad = "$_" -like 'STOP*' }
if (-not $bad) { throw 'A wrong certificate was accepted' }
& "$root\agent\Install-SBSupport.ps1" -Station https://localhost:8443 -Code $code -Thumbprint $cfg.cert_sha256

$acl = (Get-Acl "$env:ProgramFiles\SB-Support\system.token").Access | ForEach-Object { "$($_.IdentityReference)" }
"Who can read the background token: $($acl -join ', ')"
if ($acl -match 'Users') { throw 'Ordinary users can read the background token' }

Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$env:ProgramFiles\SB-Support\SBSupport.Help.ps1`" -Open" -WindowStyle Hidden
Start-Sleep 6
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function Save-Screen($name) {
    $b = [Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $root $name))
}
try { Save-Screen 'help-1.png' } catch { "No screenshot: $_" }

$login = Invoke-WebRequest https://localhost:8443/api/login -Method Post -ContentType application/json -Body (@{ password = $env:SB_PASSWORD } | ConvertTo-Json) -SessionVariable web -UseBasicParsing
$ok = $false
foreach ($i in 1..30) {
    Start-Sleep 5
    $s = Invoke-RestMethod https://localhost:8443/api/state -WebSession $web
    $row = Invoke-RestMethod https://localhost:8443/api/machine -Headers @{ Authorization = "Bearer $((Get-Content "$env:ProgramFiles\SB-Support\user.token").Trim())" }
    if ($row.checked_system -gt 0 -and $s.machines[0].helper) { $ok = $true; break }
}
Start-Sleep 50
try { Save-Screen 'help-2.png' } catch { "No screenshot: $_" }
$s = Invoke-RestMethod https://localhost:8443/api/state -WebSession $web
$s | ConvertTo-Json -Depth 8
if (-not $ok) { throw 'The background half or the Help half never reported' }
if (-not (@($s.events) | Where-Object { $_.kind -eq 'fixed' -and $_.text -like '*Y: is back*' })) { throw 'Y: was not connected' }

& "$env:ProgramFiles\SB-Support\Uninstall-SBSupport.ps1"
if (Test-Path "$env:ProgramFiles\SB-Support") { throw 'Uninstall left files behind' }
Stop-Process -Id $st.Id
'Install, report and uninstall all worked.'
