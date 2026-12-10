BeforeAll {
    $ModuleManifest = (Resolve-Path (Join-Path $PSScriptRoot '..\ModuleDevKit.psd1')).Path
    $FixtureRoot = Join-Path $TestDrive 'FormatterFixtures'
    $null = New-Item -Path $FixtureRoot -ItemType Directory

    @'
Describe 'Example' {
    It 'passes' { 1 | Should -Be 1 }
    It 'fails' { 1 | Should -Be 2 }
    It 'skips' -Skip { 1 | Should -Be 1 }
}
'@ | Set-Content -LiteralPath (Join-Path $FixtureRoot 'Mixed.Tests.ps1')

    @'
Describe 'Setup failure' {
    BeforeAll { throw 'fixture setup failed' }
    It 'does not run' { 1 | Should -Be 1 }
}
'@ | Set-Content -LiteralPath (Join-Path $FixtureRoot 'Setup.Tests.ps1')

    @'
Describe 'Broken discovery' {
    It 'cannot be parsed' {
'@ | Set-Content -LiteralPath (Join-Path $FixtureRoot 'Broken.Tests.ps1')

    @'
Describe 'Passing example' {
    It 'passes' { 1 | Should -Be 1 }
}
'@ | Set-Content -LiteralPath (Join-Path $FixtureRoot 'Passing.Tests.ps1')

    @'
Describe 'Other example' {
    It 'fails too' { 2 | Should -Be 3 }
}
'@ | Set-Content -LiteralPath (Join-Path $FixtureRoot 'Other.Tests.ps1')

    $EscapedFixtureRoot = $FixtureRoot.Replace("'", "''")
    $EscapedManifest = $ModuleManifest.Replace("'", "''")
    $Command = @"
Import-Module -Name '$EscapedManifest' -Force -ErrorAction Stop
`$FixtureResults = @{}
foreach (`$FileName in @('Mixed.Tests.ps1', 'Passing.Tests.ps1', 'Setup.Tests.ps1', 'Broken.Tests.ps1')) {
    `$Result = Invoke-Pester -Path (Join-Path '$EscapedFixtureRoot' `$FileName) -Output None -PassThru
    `$FixtureResults[`$FileName] = @{
        Default = @(`$Result | Format-MDKTestResult)
        ShowPassed = @(`$Result | Format-MDKTestResult -ShowPassed)
    }
}
`$Combined = Invoke-Pester -Path @(
    (Join-Path '$EscapedFixtureRoot' 'Mixed.Tests.ps1'),
    (Join-Path '$EscapedFixtureRoot' 'Other.Tests.ps1')
) -Output None -PassThru
`$FixtureResults.Combined = @(`$Combined | Format-MDKTestResult)
`$MissingLocation = `$Combined.Tests | Where-Object { `$_.ExpandedPath -eq 'Example.fails' }
`$MissingLocation.ScriptBlock = `$null
`$MissingLocation.StartLine = 0
`$FixtureResults.UnknownLocation = @(`$Combined | Format-MDKTestResult)
ConvertTo-Json -InputObject `$FixtureResults -Depth 5 -Compress
"@
    $HostExecutable = (Get-Process -Id $PID).Path
    $Output = @(& $HostExecutable -NoProfile -NonInteractive -Command $Command 2>&1)
    $LASTEXITCODE | Should -Be 0 -Because ($Output | Out-String)
    $FixtureResults = ($Output | Out-String) | ConvertFrom-Json -ErrorAction Stop
}

Describe 'Format-MDKTestResult' {
    It 'reports failed and skipped tests without printing passing tests by default' {
        $Text = $FixtureResults.'Mixed.Tests.ps1'.Default -join [Environment]::NewLine

        $Text | Should -Match 'Mixed\.Tests\.ps1\r?\n'
        $Text | Should -Match '3: Example\.fails \(Failed\) - Expected 2, but got 1'
        $Text | Should -Match '4: Example\.skips \(Skipped\)'
        $Text | Should -Not -Match '\[-\] Example\.'
        $Text | Should -Not -Match '\[\+\] Example\.passes'
        $Text | Should -Match 'Tests Passed: 1, Failed: 1, Skipped: 1'
    }

    It 'groups non-passing tests under their respective files' {
        $Text = $FixtureResults.Combined -join [Environment]::NewLine

        $Text | Should -Match '(?s)Mixed\.Tests\.ps1\r?\n.*3: Example\.fails.*4: Example\.skips'
        $Text | Should -Match '(?s)Other\.Tests\.ps1\r?\n.*2: Other example\.fails too'
        ([regex]::Matches($Text, 'Mixed\.Tests\.ps1\r?\n')).Count | Should -Be 1
        ([regex]::Matches($Text, 'Other\.Tests\.ps1\r?\n')).Count | Should -Be 1
    }

    It 'reports tests when location metadata is unavailable' {
        $Text = $FixtureResults.UnknownLocation -join [Environment]::NewLine

        $Text | Should -Match '(?s)<unknown file>\r?\n.*\?: Example\.fails \(Failed\) - Expected 2, but got 1'
    }

    It 'optionally includes passing tests' {
        $Text = $FixtureResults.'Passing.Tests.ps1'.ShowPassed -join [Environment]::NewLine
        $Text | Should -Match '\[\+\] Passing example\.passes'
        $Text | Should -Match 'Tests Passed: 1, Failed: 0'
    }

    It 'reports setup failures even when no test failed' {
        $Text = $FixtureResults.'Setup.Tests.ps1'.Default -join [Environment]::NewLine
        $Text | Should -Match 'Block failed: Setup failure'
        $Text | Should -Match 'fixture setup failed'
        $Text | Should -Match 'Failed Containers: \d+, Failed Blocks: [1-9]'
        $Text | Should -Not -Match 'All tests passed'
    }

    It 'reports discovery errors with the parse location' {
        $Text = $FixtureResults.'Broken.Tests.ps1'.Default -join [Environment]::NewLine
        $Text | Should -Match 'Container failed:'
        $Text | Should -Match 'Broken\.Tests\.ps1:\d+:'
        $Text | Should -Match 'Failed Containers: [1-9]'
        $Text | Should -Not -Match 'All tests passed'
    }
}
