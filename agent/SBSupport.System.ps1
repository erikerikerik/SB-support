# Runs in the background as SYSTEM, from a scheduled task. No window.
# Looks after printers, the print service and disk space.
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'SBSupport.Core.psm1') -Force
$cfg = Read-Settings
$token = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'system.token') -Raw).Trim()
$next = Get-Date
$alwaysAsk = @()
$unsent = @()
while ($true) {
    try {
        if ((Get-Date) -ge $next) {
            $round = Invoke-Round $cfg.settings 'system' $alwaysAsk
            $round.fixes = @($unsent + $round.fixes | Select-Object -Last 20)
            $unsent = $round.fixes      # kept until the station has them
            $next = (Get-Date).AddMinutes(5)
            $answer = Send-Station "$($cfg.station)/api/report" $token (New-Report 'system' $round)
            $unsent = @()
        } else {
            $answer = Send-Station "$($cfg.station)/api/poll" $token @{}
        }
        $alwaysAsk = @($answer.always_ask)
        Invoke-Approved $cfg.settings 'system' $cfg.station $token $answer
        if ($answer.rescan) { $next = Get-Date; continue }
    } catch { Write-Verbose "Station not reachable: $_" }   # checks and fixes go on without it
    Start-Sleep -Seconds 20
}
