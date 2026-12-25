# Installs the helper on this computer. Run from PowerShell as administrator.
# Get the exact line to paste from "Add a computer" on the dashboard.
param(
    [Parameter(Mandatory)][ValidatePattern('^https://[A-Za-z0-9.-]+(:\d+)?$')][string]$Station,
    [Parameter(Mandatory)][string]$Code,
    [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$Thumbprint
)
$ErrorActionPreference = 'Stop'
$me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Open PowerShell as administrator and run this again.' }
Import-Module (Join-Path $PSScriptRoot 'SBSupport.Core.psm1') -Force

Write-Host '1. Checking that this really is your station...'
$u = [Uri]$Station
$tcp = New-Object Net.Sockets.TcpClient($u.Host, $u.Port)
try {
    # Accept any certificate for a moment, only to read it. It has to match the
    # thumbprint from the dashboard before anything is trusted or sent.
    $tls = New-Object Net.Security.SslStream($tcp.GetStream(), $false, { $true })
    $tls.AuthenticateAsClient($u.Host, $null, [Security.Authentication.SslProtocols]::Tls12, $false)
    $cert = New-Object Security.Cryptography.X509Certificates.X509Certificate2($tls.RemoteCertificate)
} finally { $tcp.Close() }
$sha = [Security.Cryptography.SHA256]::Create()
$got = ([BitConverter]::ToString($sha.ComputeHash($cert.RawData))) -replace '-', ''
if ($got -ne $Thumbprint.ToUpper()) { throw 'STOP. The certificate does not match the one from your dashboard. Nothing was installed.' }
$store = New-Object Security.Cryptography.X509Certificates.X509Store('Root', 'LocalMachine')
$store.Open('ReadWrite'); $store.Add($cert); $store.Close()

Write-Host '2. Connecting to the station...'
$r = Send-Station "$Station/api/enroll" '' @{ code = $Code; machine = $env:COMPUTERNAME }

Write-Host '3. Copying files...'
$to = Get-HelperFolder
Stop-ScheduledTask -TaskName 'SB Support' -ErrorAction SilentlyContinue
[void](New-Item -ItemType Directory -Force -Path $to)
foreach ($f in 'SBSupport.Core.psm1', 'SBSupport.System.ps1', 'SBSupport.Help.ps1', 'Uninstall-SBSupport.ps1') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination $to -Force
    Unblock-File -LiteralPath (Join-Path $to $f)
}
@{ station = $Station; settings = $r.settings } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $to 'agent.json') -Encoding UTF8
Set-Content -LiteralPath (Join-Path $to 'user.token') -Value $r.user_token -Encoding ASCII
# Lock the background token to administrators BEFORE the secret goes in.
$secret = Join-Path $to 'system.token'
Set-Content -LiteralPath $secret -Value '' -Encoding ASCII
& icacls.exe $secret /inheritance:r /grant '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null
if ($LASTEXITCODE) { throw 'Could not protect the token file' }
Set-Content -LiteralPath $secret -Value $r.system_token -Encoding ASCII

Write-Host '4. Starting the background check...'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$run = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$to\SBSupport.System.ps1`""
$action = New-ScheduledTaskAction -Execute $ps -Argument $run
$when = @((New-ScheduledTaskTrigger -AtStartup), (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 10)))
$set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
$who = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
[void](Register-ScheduledTask -TaskName 'SB Support' -Action $action -Trigger $when -Settings $set -Principal $who -Force)
Start-ScheduledTask -TaskName 'SB Support'

Write-Host '5. Adding the Help icon...'
$help = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -STA -File `"$to\SBSupport.Help.ps1`""
Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name 'SBSupport' -Value "`"$ps`" $help"
$link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Help.lnk'))
$link.TargetPath = $ps; $link.Arguments = "$help -Open"; $link.WindowStyle = 7
$link.IconLocation = "$env:SystemRoot\System32\imageres.dll,94"; $link.Save()

Write-Host ''
Write-Host "Done. $env:COMPUTERNAME shows up on the dashboard within a minute."
Write-Host 'Sign out and back in once, so the Help icon starts for the person who uses this computer.'
