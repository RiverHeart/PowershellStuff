using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    function Invoke-UnreachableBooleanRule {
        param([string] $Source, [bool] $Recurse = $false)

        $Tokens = $null
        $Errors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $Errors)
        $Errors | Should -BeNullOrEmpty

        Test-UnreachableBooleanCondition -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $Recurse }
        }
    }
}

Describe 'Test-UnreachableBooleanCondition' {
    It 'reports the configuration discovery contradiction' {
        $Source = @'
$UseAlternative = $AlternativeIsCloser -or -not $PrimaryIsValid
$File = if ($UseAlternative) { $Alternative } else { $Primary }
$Data = Read-NitpickConfiguration -LiteralPath $File.FullName -Raw
if (-not $PrimaryIsValid -and -not $UseAlternative) { continue }
'@

        $Findings = @(Invoke-UnreachableBooleanRule $Source)
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/UnreachableBooleanCondition'
        $Findings[0].ViolationExtent.Text | Should -Be '-not $PrimaryIsValid -and -not $UseAlternative'
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'detects different Boolean implications and multiple conditions' {
        $Source = @'
$Result = $A -and ($B -or $C)
if ($Result -and -not $A) {}
if ($Result -and -not $B -and -not $C) {}
'@

        @(Invoke-UnreachableBooleanRule $Source) | Should -HaveCount 2
    }

    It 'does not report conditions that can be true' -ForEach @(
        @{ Source = '$Result = $A -or $B; if (-not $A -and $Result) {}' }
        @{ Source = '$Result = $A -and $B; if (-not $A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; $A = $false; if (-not $A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; $Result = $false; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; if ($Change) { $A = $true }; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; Set-Variable A $true; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; $null = [ref] $A; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; $A++; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; foreach ($A in $Items) {}; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; $local:A = $true; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; sv A $true; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; . ./change.ps1; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; $A.Clear(); if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; if ($Change) {} elseif ($A -and -not $Result) {}' }
        @{ Source = '$Result = Get-Result $A; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $A -or $B; if (($A -eq 1) -and -not $Result) {}' }
        @{ Source = 'if ($Flag) { $Result = $A -or $B }; if ($A -and -not $Result) {}' }
        @{ Source = '$Result = $Result -or $A; if ($A -and -not $Result) {}' }
    ) {
        @(Invoke-UnreachableBooleanRule $Source) | Should -BeNullOrEmpty
    }

    It 'does not conflate assignments across nested scopes' {
        $Source = '$Result = $A -or $B; function Test-Example { if ($A -and -not $Result) {} }'
        @(Invoke-UnreachableBooleanRule $Source -Recurse $true) | Should -HaveCount 0
    }

    It 'honors nested scriptblock traversal' {
        $Source = 'function Test-Example { $Result = $A -or $B; if ($A -and -not $Result) {} }'
        @(Invoke-UnreachableBooleanRule $Source) | Should -HaveCount 0
        @(Invoke-UnreachableBooleanRule $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'provides metadata and coordinated findings' {
        $Details = Test-UnreachableBooleanCondition -Details
        $Details.Name | Should -Be 'UnreachableBooleanCondition'
        $Details.Category | Should -Be 'Correctness'
        $Details.Severity | Should -Be 'Warning'
        @(Find-Nitpick -IncludeRule Nitpick/UnreachableBooleanCondition) | Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking -Script '$Result = $A -or $B; if ($A -and -not $Result) {}' `
                -IncludeRule Nitpick/UnreachableBooleanCondition -Output Object -NoSummary -ConfigData @{}
        )

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/UnreachableBooleanCondition'
    }

    It 'supports native suppression' {
        $Source = @'
$Result = $A -or $B
if ($A -and -not $Result) {} # nitpick disable-line Nitpick/UnreachableBooleanCondition
'@

        @(
            Start-Nitpicking -Script $Source -IncludeRule Nitpick/UnreachableBooleanCondition `
                -Output Object -NoSummary -ConfigData @{}
        ) | Should -HaveCount 0
    }
}
