using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    <#
    .SYNOPSIS
        Parses a fixture and invokes the identical-comparison producer.
    #>
    function Invoke-IdenticalComparisonRule {
        param(
            [string] $Source,

            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty

        Test-IdenticalComparisonOperands -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{
                SearchNestedScriptBlocks = $Recurse
            }
        }
    }
}

Describe 'Test-IdenticalComparisonOperands' {
    It 'reports identical operands for <Operator>' -ForEach @(
        @{ Operator = '-eq' }
        @{ Operator = '-ne' }
        @{ Operator = '-gt' }
        @{ Operator = '-le' }
        @{ Operator = '-like' }
        @{ Operator = '-notmatch' }
        @{ Operator = '-contains' }
        @{ Operator = '-notin' }
        @{ Operator = '-is' }
        @{ Operator = '-isnot' }
    ) {
        $Findings = @(Invoke-IdenticalComparisonRule -Source "`$Value $Operator `$Value")

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/IdenticalComparisonOperands'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].Message | Should -BeLike '*same expression*'
        $Findings[0].ViolationExtent.Text | Should -Be "`$Value $Operator `$Value"
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'normalizes insignificant expression differences' {
        $Source = '$STATE.DisplayName -eq ($state.''displayname'')'

        $Findings = @(Invoke-IdenticalComparisonRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -BeExactly $Source
    }

    It 'reports nested expressions with identical operand structures' {
        $Source = '($Left + 1) -eq ($Left + 1)'

        @(Invoke-IdenticalComparisonRule -Source $Source) | Should -HaveCount 1
    }

    It 'does not report distinct or intentionally repeated non-comparison expressions' {
        $Source = @'
$Left -eq $Right
'Value' -eq 'VALUE'
$Value -replace $Value
$Value + $Value
$Value -and $Value
'@

        @(Invoke-IdenticalComparisonRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'does not report repeated executable evaluations' {
        $Source = @'
(Get-Random) -eq (Get-Random)
(& $Factory) -eq (& $Factory)
($Items.Add(1)) -eq ($Items.Add(1))
'@

        @(Invoke-IdenticalComparisonRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'reports each matching comparison once' {
        $Source = 'if (($Left -eq $Left) -or ($Right -ne $Right)) {}'

        @(Invoke-IdenticalComparisonRule -Source $Source) | Should -HaveCount 2
    }

    It 'honors nested-scriptblock traversal' {
        $Source = 'function Test-Example { if ($Left -eq $Left) {} }'

        @(Invoke-IdenticalComparisonRule -Source $Source) | Should -HaveCount 0
        @(Invoke-IdenticalComparisonRule -Source $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'provides metadata and coordinated findings' {
        $Details = Test-IdenticalComparisonOperands -Details
        $Details.Name | Should -Be 'IdenticalComparisonOperands'
        $Details.Category | Should -Be 'Correctness'
        $Details.Severity | Should -Be 'Warning'

        @(Find-Nitpick -IncludeRule Nitpick/IdenticalComparisonOperands) |
            Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking `
                -Script '$Actual -eq $Actual' `
                -IncludeRule Nitpick/IdenticalComparisonOperands `
                -Output Object `
                -NoSummary
        )
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/IdenticalComparisonOperands'
    }

    It 'supports native suppression' {
        $Source = '$Actual -eq $Actual # nitpick disable-line Nitpick/IdenticalComparisonOperands'

        @(
            Start-Nitpicking `
                -Script $Source `
                -IncludeRule Nitpick/IdenticalComparisonOperands `
                -Output Object `
                -NoSummary
        ) | Should -HaveCount 0
    }
}
