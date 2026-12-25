# Removes the helper. Run from PowerShell as administrator.
# Lacerte setting backups in each person's AppData\Local\SB-Support are kept.
$ErrorActionPreference = 'Stop'
$to = Join-Path $env:ProgramFiles 'SB-Support'
$url = $null
if (Test-Path -LiteralPath "$to\agent.json") { $url = (Get-Content -LiteralPath "$to\agent.json" -Raw | ConvertFrom-Json).station }
Stop-ScheduledTask -TaskName 'SB Support' -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'SB Support' -Confirm:$false -ErrorAction SilentlyContinue
Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name 'SBSupport' -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*SBSupport.Help.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
$link = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Help.lnk'
if (Test-Path -LiteralPath $link) { Remove-Item -LiteralPath $link }
if (Test-Path -LiteralPath $to) { Remove-Item -LiteralPath $to -Recurse -Force }
Write-Host 'Removed. Now press Remove on the dashboard for this computer.'
if ($url) { Write-Host "The station certificate ($(([Uri]$url).Host)) is still trusted. Remove it in certlm.msc, Trusted Root Certification Authorities, if you are done with it." }
