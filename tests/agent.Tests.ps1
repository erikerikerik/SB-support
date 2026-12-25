# Runs on real Windows, in Windows PowerShell 5.1. Uses SUBST to make a real drive letter.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\agent\SBSupport.Core.psm1') -Force
    $script:latin = [Text.Encoding]::GetEncoding(28591)
}

Describe 'Lacerte paths' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid())
        $script:c = Join-Path $root 'Lacerte'; $script:share = Join-Path $root 'share'
        New-Item -ItemType Directory -Force "$c\24tax", "$c\02tax\Option02", "$share\24tax\IDATA", "$share\24tax\Shared\K1", "$share\24tax\Option24", "$share\02tax\IDATA" | Out-Null
        subst Y: $share
        $script:s = [pscustomobject]@{ lacerte = [pscustomobject]@{ local_root = $c; network_root = 'Y:\' } }
        # Binary bytes around the path, like a real settings file might have.
        [IO.File]::WriteAllBytes("$c\24tax\NETDIR.w4", $latin.GetBytes("Y:\24tax`r`n"))
        $script:body = "[IND]`r`n1=$c\24tax\IDATA`r`n11=$c\24tax\IDATA`r`n1395=$c\24tax\SHARED\K1\`r`n77=caf" + [char]0xE9 + [char]0 + [char]0xFF + "`r`n[PAR]`r`n1=$c\24tax\PDATA`r`n"
        $script:opt = "$share\24tax\Option24\OPT001.w4"
        [IO.File]::WriteAllBytes($opt, $latin.GetBytes($body))
        [IO.File]::WriteAllBytes("$share\24tax\Option24\OPINDEX.w4", [byte[]](1, 2, 3))
        Mock -ModuleName SBSupport.Core Get-RunningApp { @('explorer') }
    }
    AfterEach { subst Y: /D }

    It 'finds the wrong path through NETDIR' {
        $f = @(Test-Lacerte $s)
        $f.Count | Should -Be 1
        $f[0].id | Should -Be 'lacerte-local-path'
        $f[0].detail | Should -Match 'Y:\\24tax\\IDATA'
        $f[0].detail | Should -Not -Match 'tax\\PDATA'       # that folder is not on the share
    }
    It 'changes only those paths and keeps every other byte' {
        Repair-LacertePath $s | Should -Match 'Corrected 2 paths'
        $want = $body.Replace("`n1=$c\24tax\IDATA", "`n1=Y:\24tax\IDATA").Replace("1395=$c\24tax\SHARED\K1", '1395=Y:\24tax\SHARED\K1')
        $latin.GetString([IO.File]::ReadAllBytes($opt)) | Should -BeExactly $want
        [IO.File]::ReadAllBytes("$share\24tax\Option24\OPINDEX.w4") | Should -Be @(1, 2, 3)
        @(Test-Lacerte $s).Count | Should -Be 0
    }
    It 'saves the old settings first' {
        $m = Repair-LacertePath $s
        $dir = $m -replace '^.*saved in ', ''
        $latin.GetString([IO.File]::ReadAllBytes("$dir\24\OPT001.w4")) | Should -BeExactly $body
    }
    It 'handles an old year with local settings' {
        [IO.File]::WriteAllBytes("$c\02tax\Option02\OPT001.w2", $latin.GetBytes("[IND]`r`n1=$c\02tax\idata"))
        [void](Repair-LacertePath $s)
        $latin.GetString([IO.File]::ReadAllBytes("$c\02tax\Option02\OPT001.w2")) | Should -Be "[IND]`r`n1=Y:\02tax\idata"
    }
    It 'refuses when returns were saved on C:' {
        New-Item -ItemType Directory -Force "$c\24tax\IDATA\Detail" | Out-Null
        Set-Content "$c\24tax\IDATA\Detail\SMIT.ID4" 'x'
        (@(Test-Lacerte $s) | ForEach-Object { $_.id }) | Should -Contain 'lacerte-local-returns'
        [void](Repair-LacertePath $s)
        $latin.GetString([IO.File]::ReadAllBytes($opt)) | Should -Match ([regex]::Escape("`n1=$c\24tax\IDATA"))
    }
    It 'refuses while Lacerte is open' {
        Mock -ModuleName SBSupport.Core Get-RunningApp { @('explorer', 'w24tax') }
        { Repair-LacertePath $s } | Should -Throw '*Close Lacerte*'
    }
    It 'refuses when someone else has the settings open' {
        $h = [IO.File]::Open($opt, 'Open', 'Read', 'ReadWrite')
        try { { Repair-LacertePath $s } | Should -Throw '*in use*' } finally { $h.Close() }
        $latin.GetString([IO.File]::ReadAllBytes($opt)) | Should -BeExactly $body
    }
    It 'stays quiet when the shared drive is down' {
        subst Y: /D
        @(Test-Lacerte $s).Count | Should -Be 0
        subst Y: $share
    }
}

Describe 'Shared drive' {
    BeforeEach {
        $script:s = [pscustomobject]@{ drives = @([pscustomobject]@{ letter = 'Y'; path = '\\SRV\files' }) }
        Mock -ModuleName SBSupport.Core Test-Port { $true }
        Mock -ModuleName SBSupport.Core Test-Folder { $script:up }
        Mock -ModuleName SBSupport.Core Get-MappedPath { '\\SRV\files' }
        Mock -ModuleName SBSupport.Core Disconnect-Drive { }
        Mock -ModuleName SBSupport.Core Connect-Drive { $script:up = $true }
        Mock -ModuleName SBSupport.Core Get-RunningApp { @('explorer') }
        $script:up = $false
        InModuleScope SBSupport.Core { $script:History = @{} }
    }
    It 'reconnects by itself' {
        $r = Invoke-Round $s 'user'
        $r.fixes[0].ok | Should -BeTrue
        $r.findings.Count | Should -Be 0
    }
    It 'will not drop the drive while Lacerte or QuickBooks is open' {
        Mock -ModuleName SBSupport.Core Get-RunningApp { @('QBW32') }
        $r = Invoke-Round $s 'user'
        $r.fixes[0].detail | Should -Match 'Close these programs first.*QBW32'
        Should -Invoke -ModuleName SBSupport.Core Disconnect-Drive -Times 0 -Exactly
    }
    It 'blames the server when the server is down, and changes nothing' {
        Mock -ModuleName SBSupport.Core Test-Port { $false }
        $r = Invoke-Round $s 'user'
        $r.findings[0].id | Should -Be 'server-unreachable:srv'
        Should -Invoke -ModuleName SBSupport.Core Connect-Drive -Times 0 -Exactly
    }
    It 'stops after three failures and says so' {
        Mock -ModuleName SBSupport.Core Connect-Drive { throw 'Access is denied' }
        1..3 | ForEach-Object { $r = Invoke-Round $s 'user' }
        $r.findings[0].gave_up | Should -BeTrue
        $r = Invoke-Round $s 'user'
        $r.fixes.Count | Should -Be 0
        Should -Invoke -ModuleName SBSupport.Core Connect-Drive -Times 3 -Exactly
    }
    It 'waits when told to always ask' {
        $r = Invoke-Round $s 'user' @('map-drive')
        $r.fixes.Count | Should -Be 0
        $r.findings.Count | Should -Be 1
    }
}

Describe 'Printing' {
    BeforeEach {
        $script:s = [pscustomobject]@{ lacerte = [pscustomobject]@{ local_root = 'C:\NoLacerteHere' }; printers = @() }
        Mock -ModuleName SBSupport.Core Get-SessionId { @(0, 1, 3) }
        Mock -ModuleName SBSupport.Core Get-PrinterName { @('Canon', 'Canon (redirected 2)', 'Canon (redirected 3)', 'Microsoft Print to PDF') }
        Mock -ModuleName SBSupport.Core Get-DeadTsPort { @() }
    }
    It 'picks only printers whose session is gone' { @(Get-DeadRedirect) | Should -Be @('Canon (redirected 2)') }
    It 'clears ports by itself only when nobody is signed in' {
        Mock -ModuleName SBSupport.Core Get-RunningApp { @('explorer') }
        Repair-TsPort $false | Should -BeNullOrEmpty
    }
    It 'explains the ARM problem instead of failing' {
        $s.lacerte.local_root = "$TestDrive"
        Mock -ModuleName SBSupport.Core Get-Arch { 'ARM64' }
        (@(Test-Printing $s) | ForEach-Object { $_.id }) | Should -Contain 'pdf-printer-arm'
    }
}

Describe 'Limits' {
    It 'refuses unknown fixes and fixes for the other half' {
        (Invoke-Fix $null 'user' 'rm -rf' -Approved).ok | Should -BeFalse
        (Invoke-Fix $null 'user' 'clean-ts-ports' -Approved).ok | Should -BeFalse
    }
    It 'has the same fixes and tiers as the station' {
        $py = Get-Content (Join-Path $PSScriptRoot '..\station\station.py') -Raw
        $there = [regex]::Matches($py, '"([a-z-]+)": dict\(role="(\w+)", tier="(\w+)"') | ForEach-Object { "$($_.Groups[1].Value) $($_.Groups[2].Value) $($_.Groups[3].Value)" }
        $here = InModuleScope SBSupport.Core { $script:Fixes.Keys | ForEach-Object { "$_ $($script:Fixes[$_].Role) $($script:Fixes[$_].Tier)" } }
        ($here | Sort-Object) | Should -Be ($there | Sort-Object)
    }
}
