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

    function Invoke-FormatterFixture {
        param(
            [string] $FileName,
            [switch] $ShowPassed
        )

        $FixturePath = (Join-Path $FixtureRoot $FileName).Replace("'", "''")
        $EscapedManifest = $ModuleManifest.Replace("'", "''")
        $ShowPassedValue = if ($ShowPassed) { '$true' } else { '$false' }
        $Command = @"
Import-Module -Name '$EscapedManifest' -Force -ErrorAction Stop
`$Result = Invoke-Pester -Path '$FixturePath' -Output None -PassThru
`$Result | Format-MDKTestResult -ShowPassed:$ShowPassedValue
"@
        $HostExecutable = (Get-Process -Id $PID).Path
        $Output = @(& $HostExecutable -NoProfile -NonInteractive -Command $Command 2>&1)
        $LASTEXITCODE | Should -Be 0 -Because ($Output | Out-String)
        Write-Output ($Output | Out-String)
    }
}

Describe 'Format-MDKTestResult' {
    It 'reports failed and skipped tests without printing passing tests by default' {
        $Text = Invoke-FormatterFixture 'Mixed.Tests.ps1'

        $Text | Should -Match 'Example\.fails \(Failed\)'
        $Text | Should -Match 'Expected 2, but got 1'
        $Text | Should -Match 'Example\.skips \(Skipped\)'
        $Text | Should -Not -Match '\[\+\] Example\.passes'
        $Text | Should -Match 'Tests Passed: 1, Failed: 1, Skipped: 1'
    }

    It 'optionally includes passing tests' {
        $Text = Invoke-FormatterFixture 'Passing.Tests.ps1' -ShowPassed
        $Text | Should -Match '\[\+\] Passing example\.passes'
        $Text | Should -Match 'Tests Passed: 1, Failed: 0'
    }

    It 'reports setup failures even when no test failed' {
        $Text = Invoke-FormatterFixture 'Setup.Tests.ps1'
        $Text | Should -Match 'Block failed: Setup failure'
        $Text | Should -Match 'fixture setup failed'
        $Text | Should -Match 'Failed Containers: \d+, Failed Blocks: [1-9]'
        $Text | Should -Not -Match 'All tests passed'
    }

    It 'reports discovery errors with the parse location' {
        $Text = Invoke-FormatterFixture 'Broken.Tests.ps1'
        $Text | Should -Match 'Container failed:'
        $Text | Should -Match 'Broken\.Tests\.ps1:\d+:'
        $Text | Should -Match 'Failed Containers: [1-9]'
        $Text | Should -Not -Match 'All tests passed'
    }
}
