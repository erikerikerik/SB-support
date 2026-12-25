# SB Support helper: checks, fixes and the link to the main station.
# Runs on Windows PowerShell 5.1, which every supported Windows already has.
# Keep this file plain ASCII. PowerShell 5.1 misreads other characters.

$script:Version = '0.1.0'
$script:History = @{}
$script:Latin1 = [Text.Encoding]::GetEncoding(28591)   # one byte in, same byte out

# The complete list of things this helper is able to change. The station can
# name one of these. It cannot send anything else.
$script:Fixes = @{
    'map-drive'             = @{ Role = 'user';   Tier = 'auto'; Run = { param($s, $approved) Repair-Drive $s } }
    'lacerte-paths'         = @{ Role = 'user';   Tier = 'ask';  Run = { param($s, $approved) Repair-LacertePath $s } }
    'start-spooler'         = @{ Role = 'system'; Tier = 'auto'; Run = { param($s, $approved) Repair-Spooler } }
    'remove-dead-redirects' = @{ Role = 'system'; Tier = 'auto'; Run = { param($s, $approved) Repair-DeadRedirect } }
    'clean-ts-ports'        = @{ Role = 'system'; Tier = 'auto'; Run = { param($s, $approved) Repair-TsPort $approved } }
}

# ---------------------------------------------------------------- small parts

function New-Finding {
    param($Id, $Area, $Level, $Title, $Detail, $Fix)
    @{ id = $Id.ToLower(); area = $Area; level = $Level; title = $Title; detail = $Detail; fix = $Fix }
}

function Test-Port {
    param([string]$HostName, [int]$Port, [int]$Milliseconds = 2500)
    $c = New-Object Net.Sockets.TcpClient
    try {
        $t = $c.ConnectAsync($HostName, $Port)
        return ($t.Wait($Milliseconds) -and $c.Connected)
    } catch { return $false } finally { $c.Close() }
}

# Thin wrappers around Windows, so the tests can stand in for them.
function Test-Folder { param($Path) try { [IO.Directory]::Exists($Path) } catch { $false } }
function Get-RunningApp { @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique) }
function Get-SessionId { @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty SessionId -Unique) }
function Get-PrinterName { @(Get-Printer -ErrorAction Stop | Select-Object -ExpandProperty Name) }
function Get-FreeGB { [math]::Round((New-Object IO.DriveInfo 'C').AvailableFreeSpace / 1GB, 1) }
function Get-Arch { if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE } }
function Get-MappedPath {
    param($Letter)
    $k = Get-ItemProperty -Path "HKCU:\Network\$Letter" -ErrorAction SilentlyContinue
    if ($k) { $k.RemotePath }
}
# WScript.Network fails straight away when a password is needed. "net use"
# would sit there waiting for someone to type one.
function Connect-Drive { param($Letter, $Path) (New-Object -ComObject WScript.Network).MapNetworkDrive("${Letter}:", $Path, $true) }
function Disconnect-Drive { param($Letter) (New-Object -ComObject WScript.Network).RemoveNetworkDrive("${Letter}:", $true, $true) }

function Get-BusyApp {
    # Programs that may hold client files open on the shared drive.
    @(Get-RunningApp | Where-Object { $_ -match '^(w\d\dtax|taxplan.*|qbw(32|64)?|dms.*|officetools.*)$' })
}

# --------------------------------------------------------------- shared drive

function Test-Drive {
    param($Settings)
    foreach ($d in @($Settings.drives)) {
        $server = ($d.path -split '\\')[2]
        $drive = "$($d.letter):"
        if (-not (Test-Port $server 445)) {
            New-Finding "server-unreachable:$server" 'drive' 'bad' "Cannot reach the server $server" `
                "This computer gets no answer from $server on the file sharing port. If only this computer sees it, check its network or VPN. If several do, check $server." $null
            continue
        }
        if (Test-Folder "$drive\") {
            $now = Get-MappedPath $d.letter
            if ($now -and $now.TrimEnd('\') -ne $d.path.TrimEnd('\')) {
                New-Finding "drive-elsewhere:$($d.letter)" 'drive' 'warn' "$drive points to a different folder" `
                    "$drive goes to $now, but the office setting is $($d.path). Left alone in case it is on purpose." $null
            }
            continue
        }
        New-Finding "drive-lost:$($d.letter)" 'drive' 'bad' "$drive is not connected" `
            "$server is answering, but $drive does not open on this computer." 'map-drive'
    }
}

function Repair-Drive {
    param($Settings)
    $done = @()
    foreach ($d in @($Settings.drives)) {
        $drive = "$($d.letter):"
        if (Test-Folder "$drive\") { continue }
        if (Get-MappedPath $d.letter) {
            # Dropping a half-dead drive while a program still has client files
            # open on it can damage those files.
            $busy = @(Get-BusyApp)
            if ($busy.Count) { throw "Close these programs first, then it can reconnect ${drive} $($busy -join ', ')" }
            try { Disconnect-Drive $d.letter } catch { Write-Verbose "Nothing to disconnect: $_" }
        }
        try { Connect-Drive $d.letter $d.path } catch { throw "Windows would not connect ${drive} $($_.Exception.Message)" }
        if (-not (Test-Folder "$drive\")) { throw "$drive was mapped but still does not open" }
        $done += "$drive is back"
    }
    if ($done.Count) { $done -join ', ' } else { 'It was already connected' }
}

# -------------------------------------------------------------------- Lacerte
#
# How Lacerte finds client files (see docs/LACERTE.md for sources):
#   C:\Lacerte\24tax\NETDIR.w4        -> the shared "system file path"
#   <system path>\Option24\OPT001.w4  -> one person's settings
#       1=Y:\24tax\IDATA              -> the data path for that kind of return

function Get-LacerteOptionFile {
    param($Settings)
    $root = $Settings.lacerte.local_root
    if (-not (Test-Folder $root)) { return }
    foreach ($dir in Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue) {
        if ($dir.Name -notmatch '^(\d\d)tax$') { continue }
        $yy = $Matches[1]
        $digit = $yy.Substring(1)
        $system = $dir.FullName
        $net = Join-Path $dir.FullName "NETDIR.w$digit"
        if (Test-Path -LiteralPath $net) {
            $raw = $script:Latin1.GetString([IO.File]::ReadAllBytes($net))
            if ($raw -match "(?i)((?:[A-Z]:|\\\\)[^\x00-\x1f`"<>|]*?${yy}tax)(?![A-Za-z0-9])") { $system = $Matches[1] }
        }
        $opt = Join-Path $system "Option$yy"
        if (-not (Test-Folder $opt)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $opt -File -ErrorAction SilentlyContinue) {
            # OPINDEX is binary and Intuit staff say never to edit it.
            if ($f.Name -match "^(OPT\d+|OPMaster)\.w$digit$") { @{ Year = $yy; File = $f.FullName } }
        }
    }
}

function Get-LocalReturnCount {
    param($Settings, $Year, $Folder)
    $detail = [IO.Path]::Combine($Settings.lacerte.local_root, "${Year}tax", $Folder, 'Detail')
    if (-not (Test-Folder $detail)) { return 0 }
    @(Get-ChildItem -LiteralPath $detail -File -ErrorAction SilentlyContinue).Count
}

function Get-LacertePathPlan {
    # Reads option text. Returns each line that points to C: and what it should be.
    param($Settings, $Year, [string]$Text)
    $local = [regex]::Escape($Settings.lacerte.local_root.TrimEnd('\'))
    $rx = "(?im)^(?<key>1|1395)=(?<old>$local\\${Year}tax\\(?<tail>(?<folder>[A-Z]data)|shared\\k1))(?=\\?\r?$)"
    foreach ($m in [regex]::Matches($Text, $rx)) {
        $new = $Settings.lacerte.network_root.TrimEnd('\') + "\${Year}tax\" + $m.Groups['tail'].Value
        @{ Index = $m.Groups['old'].Index; Old = $m.Groups['old'].Value; New = $new; Folder = $m.Groups['folder'].Value }
    }
}

function Test-Lacerte {
    param($Settings)
    $l = $Settings.lacerte
    if (-not $l -or -not $l.network_root) { return }
    if (-not (Test-Folder $l.network_root)) { return }   # the drive check already covers this
    $wrong = @{}; $stranded = @{}
    foreach ($o in @(Get-LacerteOptionFile $Settings)) {
        try { $text = $script:Latin1.GetString([IO.File]::ReadAllBytes($o.File)) } catch { continue }
        foreach ($p in @(Get-LacertePathPlan $Settings $o.Year $text)) {
            if (-not (Test-Folder $p.New)) { continue }
            $n = 0
            if ($p.Folder) { $n = Get-LocalReturnCount $Settings $o.Year $p.Folder }
            if ($n) { $stranded["20$($o.Year) $($p.Folder.ToUpper())"] = $n }
            else { $wrong["$($p.Old) should be $($p.New)"] = $o.Year }
        }
    }
    if ($wrong.Count) {
        $years = @($wrong.Values | Sort-Object -Unique) -join ', '
        New-Finding 'lacerte-local-path' 'lacerte' 'bad' "Lacerte is looking on C: instead of the shared drive (years: $years)" `
            ((@($wrong.Keys | Sort-Object) -join "`n") + "`nThe right folders exist. Everyone who uses these years should close Lacerte before this is fixed.") 'lacerte-paths'
    }
    if ($stranded.Count) {
        $list = @($stranded.Keys | Sort-Object | ForEach-Object { "$_ ($($stranded[$_]) files)" }) -join ', '
        New-Finding 'lacerte-local-returns' 'lacerte' 'bad' 'Client files are saved on this computer, not on the shared drive' `
            "Found on C: $list. Someone may have worked here while Lacerte pointed to the wrong place. Changing the path now would hide those returns, so it was left alone. Compare them with the shared copy first." $null
    }
}

function Repair-LacertePath {
    param($Settings)
    if (@(Get-RunningApp | Where-Object { $_ -match '^w\d\dtax$' }).Count) { throw 'Close Lacerte on this computer first' }
    $changed = 0
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) "SB-Support\backups\$stamp"
    foreach ($o in @(Get-LacerteOptionFile $Settings)) {
        $fs = $null
        # Opening with no sharing fails if anyone else has the file open. That is wanted.
        try { $fs = [IO.File]::Open($o.File, 'Open', 'ReadWrite', 'None') }
        catch { throw "$(Split-Path $o.File -Leaf) for 20$($o.Year) is in use or read-only. Changed $changed so far." }
        try {
            $bytes = New-Object byte[] $fs.Length
            $at = 0
            while ($at -lt $bytes.Length) {
                $got = $fs.Read($bytes, $at, $bytes.Length - $at)
                if ($got -le 0) { throw 'Could not read the whole file' }
                $at += $got
            }
            $text = $script:Latin1.GetString($bytes)
            $plan = @(Get-LacertePathPlan $Settings $o.Year $text | Where-Object {
                (Test-Folder $_.New) -and -not ($_.Folder -and (Get-LocalReturnCount $Settings $o.Year $_.Folder)) })
            if (-not $plan.Count) { continue }
            $keep = Join-Path $backup $o.Year
            [void](New-Item -ItemType Directory -Force -Path $keep)
            [IO.File]::WriteAllBytes((Join-Path $keep (Split-Path $o.File -Leaf)), $bytes)
            foreach ($p in ($plan | Sort-Object { $_.Index } -Descending)) {
                $text = $text.Remove($p.Index, $p.Old.Length).Insert($p.Index, $p.New)
                $changed++
            }
            $out = $script:Latin1.GetBytes($text)
            $fs.Position = 0
            $fs.Write($out, 0, $out.Length)
            $fs.SetLength($out.Length)
            $fs.Flush($true)
        } finally { $fs.Close() }
    }
    if ($changed) { "Corrected $changed paths. Old settings saved in $backup" } else { 'Nothing needed changing' }
}

# ------------------------------------------------------------------- printing

$script:RdpBus = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses\{28d78fad-5a12-11d1-ae5b-0000f803a8c2}\##?#ROOT#RDPBUS#0000#{28d78fad-5a12-11d1-ae5b-0000f803a8c2}'

function Get-DeadTsPort {
    foreach ($k in @(Get-ChildItem -LiteralPath $script:RdpBus -ErrorAction SilentlyContinue)) {
        if ($k.PSChildName -notmatch '^#TS\d+$') { continue }
        $p = Get-ItemProperty -LiteralPath (Join-Path $k.PSPath 'Device Parameters') -ErrorAction SilentlyContinue
        if ($p -and $p.'Port Description' -eq 'Inactive TS Port') { $k.PSPath }
    }
}

function Get-DeadRedirect {
    # Windows names these "Canon (redirected 5)", where 5 is the session.
    # If nothing at all is running in session 5, that person is gone.
    $live = @(Get-SessionId)
    @(Get-PrinterName | Where-Object { $_ -match '\(redirected (\d+)\)\s*$' -and $live -notcontains [int]$Matches[1] })
}

function Test-Printing {
    param($Settings)
    $spooler = Get-Service -Name Spooler -ErrorAction SilentlyContinue
    if ($spooler -and $spooler.Status -ne 'Running') {
        New-Finding 'spooler-stopped' 'printing' 'bad' 'The print service is stopped' 'Nothing can print until it runs.' 'start-spooler'
        return
    }
    $dead = @(Get-DeadRedirect)
    if ($dead.Count) {
        New-Finding 'dead-redirects' 'printing' 'warn' "$($dead.Count) leftover printers from old remote sessions" ($dead -join ', ') 'remove-dead-redirects'
    }
    $limit = 25
    if ($Settings.ts_port_limit) { $limit = [int]$Settings.ts_port_limit }
    $ports = @(Get-DeadTsPort).Count
    if ($ports -ge $limit) {
        New-Finding 'dead-ts-ports' 'printing' 'warn' "$ports old printer ports have piled up" `
            'Each remote sign-in can leave one behind. Too many slow down sign-in and stop printers appearing. This clears by itself when nobody is signed in, or press the button to do it now (printing pauses for a few seconds).' 'clean-ts-ports'
    }
    foreach ($p in @($Settings.printers)) {
        if (-not $p.host) { continue }
        $port = 9100
        if ($p.port) { $port = [int]$p.port }
        if (-not (Test-Port $p.host $port)) {
            New-Finding "printer-offline:$($p.host -replace '[^A-Za-z0-9]', '-')" 'printing' 'warn' "$($p.name) is not answering" `
                "No answer at $($p.host). Check that it is on and connected, and that the VPN to that office is up." $null
        }
    }
    if (Test-Folder $Settings.lacerte.local_root) {
        if (-not (@(Get-PrinterName) -match '^Lacerte Tax PDF')) {
            if ((Get-Arch) -eq 'ARM64') {
                New-Finding 'pdf-printer-arm' 'printing' 'warn' "Lacerte's PDF printer cannot install on this computer" `
                    "This is Windows on ARM. Lacerte's installer brings an Amyuni PDF driver that does not work here. Print returns to Microsoft Print to PDF, or use one of the office VMs. See docs/PRINTERS.md." $null
            } else {
                New-Finding 'pdf-printer-missing' 'printing' 'warn' "Lacerte's PDF printer is missing" `
                    'Close Lacerte, open C:\Lacerte\YYtax for the newest year, right-click lacertepdf_450_tool.exe and choose Run as administrator. Or use Lacerte Tool Hub, Print tab.' $null
            }
        }
    }
}

function Repair-Spooler { Start-Service -Name Spooler -ErrorAction Stop; 'Print service is running' }

function Repair-DeadRedirect {
    $dead = @(Get-DeadRedirect); $n = 0
    foreach ($name in $dead) { Remove-Printer -Name $name -ErrorAction Stop; $n++ }
    "Removed $n leftover printers"
}

function Repair-TsPort {
    param($Approved)
    if (-not $Approved -and (Get-RunningApp) -contains 'explorer') { return $null }   # wait until nobody is signed in
    if (@(Get-Printer | Get-PrintJob -ErrorAction SilentlyContinue).Count) { throw 'Something is printing right now. Try again when it is done.' }
    $ports = @(Get-DeadTsPort)
    foreach ($p in $ports) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop }
    Restart-Service -Name Spooler -Force -ErrorAction Stop
    "Cleared $($ports.Count) old printer ports"
}

# ------------------------------------------------------------------- computer

function Test-Computer {
    param($Settings)
    $free = Get-FreeGB
    $warn = 20; $bad = 8
    if ($Settings.disk_warn_gb) { $warn = $Settings.disk_warn_gb }
    if ($Settings.disk_bad_gb) { $bad = $Settings.disk_bad_gb }
    if ($free -lt $warn) {
        $level = 'warn'
        if ($free -lt $bad) { $level = 'bad' }
        New-Finding 'disk-low' 'computer' $level "Only $free GB free on C:" 'A nearly full disk makes the whole computer lag. Make room or grow the virtual disk.' $null
    }
}

# --------------------------------------------------------------- check and fix

function Invoke-Check {
    param($Settings, [string]$Role)
    if ($Role -eq 'user') { $tests = 'Test-Drive', 'Test-Lacerte' } else { $tests = 'Test-Printing', 'Test-Computer' }
    foreach ($t in $tests) {
        try { & $t $Settings } catch {
            New-Finding "check-failed:$($t.ToLower() -replace '[^a-z-]', '')" 'computer' 'warn' 'One of the checks could not run' "${t}: $($_.Exception.Message)" $null
        }
    }
}

function Invoke-Fix {
    # Returns a result, or nothing if the fix chose to wait.
    param($Settings, [string]$Role, [string]$Fix, [switch]$Approved, $Command)
    $f = $script:Fixes[$Fix]
    if (-not $f -or $f.Role -ne $Role) { return @{ fix = $Fix; ok = $false; detail = 'This helper does not know that fix'; command = $Command } }
    if (-not $Approved) {
        # Three tries an hour. After that something else is wrong and a person should look.
        $recent = @($script:History[$Fix] | Where-Object { $_ -and $_ -gt (Get-Date).AddHours(-1) })
        if ($recent.Count -ge 3) { return }
    }
    try {
        $detail = & $f.Run $Settings ([bool]$Approved)
        if ($null -eq $detail) { return }
        $r = @{ fix = $Fix; ok = $true; detail = "$detail"; command = $Command }
    } catch { $r = @{ fix = $Fix; ok = $false; detail = $_.Exception.Message; command = $Command } }
    if (-not $Approved) { $script:History[$Fix] = $recent + (Get-Date) }
    $r
}

function Invoke-Round {
    # Check, fix what is safe to fix, check again.
    param($Settings, [string]$Role, $AlwaysAsk = @())
    $findings = @(Invoke-Check $Settings $Role)
    $results = @()
    foreach ($fix in @($findings | ForEach-Object { $_.fix } | Where-Object { $_ } | Select-Object -Unique)) {
        if ($script:Fixes[$fix].Tier -ne 'auto' -or $AlwaysAsk -contains $fix) { continue }
        $r = Invoke-Fix $Settings $Role $fix
        if ($r) { $results += $r }
    }
    if ($results.Count) { $findings = @(Invoke-Check $Settings $Role) }
    foreach ($f in $findings) {
        if ($f.fix) {
            $tries = @($script:History[$f.fix] | Where-Object { $_ -and $_ -gt (Get-Date).AddHours(-1) })
            $f.gave_up = ($tries.Count -ge 3)
        }
    }
    @{ findings = $findings; fixes = $results }
}

# -------------------------------------------------------------------- station

function Send-Station {
    param([string]$Url, [string]$Token, $Body)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $a = @{ Uri = $Url; Headers = @{ Authorization = "Bearer $Token" }; TimeoutSec = 20; UseBasicParsing = $true }
    if ($null -ne $Body) {
        $a.Method = 'Post'
        $a.ContentType = 'application/json; charset=utf-8'
        $a.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 6 -Compress))
    }
    Invoke-RestMethod @a
}

function New-Report {
    param([string]$Role, $Round, [switch]$HelpOpened)
    @{
        role = $Role; version = $script:Version; arch = Get-Arch; os = [Environment]::OSVersion.VersionString
        user = [Environment]::UserName; findings = @($Round.findings); fixes = @($Round.fixes); help_opened = [bool]$HelpOpened
    }
}

function Invoke-Approved {
    # Carry out approved fixes, then tell the station how they went.
    param($Settings, [string]$Role, [string]$Station, [string]$Token, $Answer)
    if (-not @($Answer.commands).Count) { return }
    $results = @()
    foreach ($c in @($Answer.commands)) { $results += Invoke-Fix $Settings $Role $c.fix -Approved -Command $c.id }
    $round = @{ findings = @(Invoke-Check $Settings $Role); fixes = $results }
    [void](Send-Station "$Station/api/report" $Token (New-Report $Role $round))
}

function Get-HelperFolder { Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'SB-Support' }
function Read-Settings { Get-Content -LiteralPath (Join-Path $PSScriptRoot 'agent.json') -Raw | ConvertFrom-Json }

Export-ModuleMember -Function *
