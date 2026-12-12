using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    <#
    .SYNOPSIS
        Parses a fixture and invokes the misleading-control producer.
    #>
    function Invoke-ControlContextRule {
        param(
            [string] $Source,

            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty

        Test-MisleadingBreakContinueContext -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{
                SearchNestedScriptBlocks = $Recurse
            }
        }
    }
}

Describe 'Test-MisleadingBreakContinueContext' {
    It 'reports unconsumed <Keyword> in a <Invocation> callback' -ForEach @(
        @{ Keyword = 'break'; Invocation = 'ForEach-Object'; Source = '1..3 | ForEach-Object { break }' }
        @{ Keyword = 'continue'; Invocation = 'ForEach-Object -Process'; Source = '1..3 | ForEach-Object -Process { continue }' }
        @{ Keyword = 'break'; Invocation = 'percent alias'; Source = '1..3 | % { if ($_) { break } }' }
        @{ Keyword = 'continue'; Invocation = 'Begin block'; Source = '1..3 | ForEach-Object -Begin { continue } -Process { $_ }' }
        @{ Keyword = 'break'; Invocation = 'End block'; Source = '1..3 | ForEach-Object -Process { $_ } -End { break }' }
    ) {
        $Findings = @(Invoke-ControlContextRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/MisleadingBreakContinueContext'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].ViolationExtent.Text | Should -BeExactly $Keyword
        $Findings[0].Message | Should -BeLike "*'$Keyword'*ForEach-Object*"
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report controls consumed inside the callback' {
        $Source = @'
1 | ForEach-Object {
    foreach ($Item in 1..2) { break }
    while ($true) { continue }
    switch (1) { 1 { break } }
    :local for ($Index = 0; $Index -lt 1; $Index++) { break local }
}
'@

        @(Invoke-ControlContextRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'reports a label targeting an enclosing structure' {
        $Source = ':outer foreach ($Item in 1..2) { 1 | ForEach-Object { break outer } }'

        $Findings = @(Invoke-ControlContextRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be 'break outer'
    }

    It 'does not inspect deferred or parallel callbacks' {
        $Source = @'
1 | ForEach-Object { $Later = { break } }
1 | ForEach-Object -Parallel { continue } -ThrottleLimit 2
'@

        @(Invoke-ControlContextRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'reports each unconsumed control statement once' {
        $Source = '1 | ForEach-Object { if ($_) { break }; continue }'

        @(Invoke-ControlContextRule -Source $Source) | Should -HaveCount 2
    }

    It 'honors nested-scriptblock traversal' {
        $Source = 'function Invoke-Example { 1 | ForEach-Object { break } }'

        @(Invoke-ControlContextRule -Source $Source) | Should -HaveCount 0
        @(Invoke-ControlContextRule -Source $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'provides metadata, discovery, and coordinated findings' {
        $Details = Test-MisleadingBreakContinueContext -Details
        $Details.Name | Should -Be 'MisleadingBreakContinueContext'
        $Details.Category | Should -Be 'Correctness'
        $Details.Severity | Should -Be 'Warning'

        @(Find-Nitpick -IncludeRule Nitpick/MisleadingBreakContinueContext) |
            Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking `
                -Script '1 | ForEach-Object { break }' `
                -IncludeRule Nitpick/MisleadingBreakContinueContext `
                -Output Object `
                -NoSummary
        )
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/MisleadingBreakContinueContext'
    }

    It 'supports exact qualified suppression' {
        $Source = '1 | ForEach-Object { break } # nitpick disable-line Nitpick/MisleadingBreakContinueContext'

        @(
            Start-Nitpicking `
                -Script $Source `
                -IncludeRule Nitpick/MisleadingBreakContinueContext `
                -Output Object `
                -NoSummary
        ) | Should -HaveCount 0
    }
}
