# The Help window and its icon by the clock. Runs as the person signed in,
# because Windows gives each person their own drive letters.
param([switch]$Open)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

# One copy per person. A second start just tells the first one to open.
$created = $false
$mutex = New-Object Threading.Mutex($true, 'Local\SBSupportHelper', [ref]$created)
$signal = New-Object Threading.EventWaitHandle($false, 'AutoReset', 'Local\SBSupportOpen')
if (-not $created) { if ($Open) { [void]$signal.Set() }; return }

$ui = [hashtable]::Synchronized(@{
    Folder = $PSScriptRoot; Busy = $false; Opened = $false; Question = $null
    Result = $null; Answer = $null; Error = $null; Ticket = 0; AlwaysAsk = @()
})

# All slow work happens here, away from the window, so it never freezes.
$work = {
    param($ui, $job, $helpOpened, $question)
    try {
        Import-Module (Join-Path $ui.Folder 'SBSupport.Core.psm1')
        $cfg = Read-Settings
        $token = (Get-Content -LiteralPath (Join-Path $ui.Folder 'user.token') -Raw).Trim()
        if ($job -eq 'ask') {
            $r = Send-Station "$($cfg.station)/api/ticket" $token @{ text = $question; user = [Environment]::UserName }
            $ui.Ticket = $r.id
            $ui.Answer = $r.reply
        } elseif ($job -eq 'poll') {
            $a = Send-Station "$($cfg.station)/api/poll" $token @{}
            $ui.AlwaysAsk = @($a.always_ask)
            Invoke-Approved $cfg.settings 'user' $cfg.station $token $a
            if ($ui.Ticket) { $ui.Answer = (Send-Station "$($cfg.station)/api/ticket/$($ui.Ticket)" $token $null).reply }
        } else {
            $asked = 0
            $round = Invoke-Round $cfg.settings 'user' $ui.AlwaysAsk
            $all = @($round.findings); $online = $true
            try {
                $a = Send-Station "$($cfg.station)/api/report" $token (New-Report 'user' $round -HelpOpened:$helpOpened)
                $ui.AlwaysAsk = @($a.always_ask)
                Invoke-Approved $cfg.settings 'user' $cfg.station $token $a
                if ($helpOpened) {
                    # Give the background half a minute to check printers and disk too.
                    $asked = (Send-Station "$($cfg.station)/api/machine" $token $null).now
                    for ($i = 0; $i -lt 15; $i++) {
                        $m = Send-Station "$($cfg.station)/api/machine" $token $null
                        if ($m.checked_system -gt $asked) { break }
                        Start-Sleep -Seconds 3
                    }
                    $all = @($m.findings)
                }
            } catch { $online = $false }
            $ui.Result = @{ findings = $all; fixes = @($round.fixes); online = $online; help = $helpOpened }
        }
    } catch { $ui.Error = "$job`: $($_.Exception.Message)" }
    $ui.Busy = $false
}
# History of recent tries must survive between rounds, so the same runspace is reused.
$space = [runspacefactory]::CreateRunspace()
$space.ApartmentState = 'STA'
$space.Open()
$script:shell = $null
function Start-Work([string]$job, [bool]$help = $false, [string]$question = '') {
    if ($ui.Busy) { return $false }
    $ui.Busy = $true
    if ($script:shell) { $script:shell.Dispose() }
    $script:shell = [powershell]::Create()
    $script:shell.Runspace = $space
    [void]$script:shell.AddScript($work).AddArgument($ui).AddArgument($job).AddArgument($help).AddArgument($question)
    [void]$script:shell.BeginInvoke()
    return $true
}

# ---- window ----
$indigo = [Drawing.Color]::FromArgb(63, 58, 140); $teal = [Drawing.Color]::FromArgb(11, 111, 117)
$form = New-Object Windows.Forms.Form -Property @{
    Text = 'Help'; ClientSize = '460,470'; FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; StartPosition = 'CenterScreen'
    Font = (New-Object Drawing.Font('Segoe UI', 10)); BackColor = 'White'; AutoScaleMode = 'Dpi'
}
$head = New-Object Windows.Forms.Label -Property @{ Location = '20,18'; Size = '420,34'; Font = (New-Object Drawing.Font('Segoe UI Semibold', 15)); ForeColor = $indigo }
$bar = New-Object Windows.Forms.ProgressBar -Property @{ Location = '20,58'; Size = '420,6'; Style = 'Marquee'; MarqueeAnimationSpeed = 30 }
$list = New-Object Windows.Forms.TextBox -Property @{ Location = '20,76'; Size = '420,150'; Multiline = $true; ReadOnly = $true; BorderStyle = 'None'; BackColor = 'White'; ScrollBars = 'Vertical'; TabStop = $false }
$ask = New-Object Windows.Forms.Label -Property @{ Location = '20,236'; Size = '420,42'; Text = "Still stuck? Say what is wrong in your own words.`nLeave out client names and Social Security numbers." }
$box = New-Object Windows.Forms.TextBox -Property @{ Location = '20,284'; Size = '420,84'; Multiline = $true; MaxLength = 1500; AccessibleName = 'What is wrong?' }
$send = New-Object Windows.Forms.Button -Property @{ Location = '20,378'; Size = '200,36'; Text = 'Send to support'; FlatStyle = 'Flat'; BackColor = $teal; ForeColor = 'White' }
$again = New-Object Windows.Forms.Button -Property @{ Location = '240,378'; Size = '200,36'; Text = 'Check again'; FlatStyle = 'Flat' }
$foot = New-Object Windows.Forms.Label -Property @{ Location = '20,424'; Size = '420,42'; ForeColor = $indigo }
$form.Controls.AddRange(@($head, $bar, $list, $ask, $box, $send, $again, $foot))

$script:wantCheck = $false
function Open-Window {
    $form.Show(); $form.WindowState = 'Normal'; $form.Activate()
    $head.Text = 'Checking this computer...'; $list.Text = 'Shared drive, Lacerte, printers and disk space. This takes up to a minute.'
    $bar.Visible = $true; $foot.Text = ''; $script:wantCheck = $true
}
function Show-Result($r) {
    $bar.Visible = $false
    $lines = @()
    foreach ($f in @($r.fixes)) { if ($f.ok) { $lines += "Fixed: $($f.detail)" } else { $lines += "Could not fix: $($f.detail)" } }
    foreach ($f in @($r.findings)) { $lines += "Still wrong: $($f.title)" }
    if (-not $r.online) { $lines += 'The main station is not answering, so only part of the check could run. Contact support another way if this is urgent.' }
    $good = @($r.fixes | Where-Object { $_.ok }).Count
    if (@($r.findings).Count) { $head.Text = 'Something still needs support' }
    elseif (-not $r.online) { $head.Text = 'Could not finish checking' }
    elseif ($good) { $head.Text = 'Fixed. Please try again' }
    else { $head.Text = 'Everything checks out'; $lines += 'No known problem was found. If something is still wrong, describe it below.' }
    $list.Text = $lines -join "`r`n`r`n"
}
$form.Add_FormClosing({ param($s, $e) if ($e.CloseReason -eq 'UserClosing') { $e.Cancel = $true; $form.Hide() } })
$again.Add_Click({ Open-Window })
$send.Add_Click({
    if ($box.Text.Trim()) { $ui.Question = $box.Text.Trim(); $send.Enabled = $false; $foot.Text = 'Sending...' }
    else { $foot.Text = 'Type what is wrong first.'; $box.Focus() }
})

$tray = New-Object Windows.Forms.NotifyIcon -Property @{ Icon = [Drawing.SystemIcons]::Information; Text = 'Help'; Visible = $true }
$tray.Add_MouseClick({ Open-Window })

$script:nextCheck = (Get-Date).AddSeconds(15)
$script:nextPoll = (Get-Date).AddSeconds(40)
$script:sending = $false
$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 500 }
$timer.Add_Tick({
    if ($signal.WaitOne(0)) { Open-Window }
    if ($ui.Busy) { return }
    if ($ui.Error) {
        if ($script:sending) { $foot.Text = 'That did not send. The main station is not answering. Contact support another way.'; $send.Enabled = $true; $script:sending = $false }
        elseif ($bar.Visible -and $form.Visible -and -not $script:wantCheck) { $bar.Visible = $false; $head.Text = 'Could not finish checking'; $list.Text = $ui.Error }
        $ui.Error = $null
    }
    if ($ui.Result) {
        $r = $ui.Result; $ui.Result = $null
        if ($r.help) { Show-Result $r }
    }
    if ($ui.Answer) {
        if ($script:sending) { $box.Text = ''; $send.Enabled = $true; $script:sending = $false }
        if ($foot.Text -ne $ui.Answer) {
            $foot.Text = $ui.Answer
            if (-not $form.Visible) { $tray.ShowBalloonTip(8000, 'Support answered', $ui.Answer, 'Info') }
        }
        $ui.Answer = $null
    }
    $now = Get-Date
    if ($ui.Question) { $q = $ui.Question; $ui.Question = $null; $script:sending = $true; [void](Start-Work 'ask' $false $q) }
    elseif ($script:wantCheck) { if (Start-Work 'check' $true) { $script:wantCheck = $false; $script:nextCheck = $now.AddMinutes(5) } }
    elseif ($now -ge $script:nextCheck) { [void](Start-Work 'check'); $script:nextCheck = $now.AddMinutes(5) }
    elseif ($now -ge $script:nextPoll) { [void](Start-Work 'poll'); $script:nextPoll = $now.AddSeconds(30) }
})
$timer.Start()
if ($Open) { Open-Window }
try { [Windows.Forms.Application]::Run() } finally { $tray.Dispose(); $mutex.Dispose() }
