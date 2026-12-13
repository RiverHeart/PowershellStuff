using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    <#
    .SYNOPSIS
        Parses a fixture and invokes the assignment producer.

    .PARAMETER Source
        PowerShell source to analyze.

    .PARAMETER Recurse
        Whether to inspect nested scriptblocks.

    .EXAMPLE
        Invoke-AssignmentWithoutSuccessOutputRule -Source '$result = Get-Process | Out-Null'

        Reports one finding. The helper is defined in the test scope.
    #>
    function Invoke-AssignmentWithoutSuccessOutputRule {
        param(
            [string] $Source,
            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty
        Test-AssignmentWithoutSuccessOutput -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $Recurse }
        }
    }
}

Describe 'Test-AssignmentWithoutSuccessOutput' {
    It 'reports <Description>' -ForEach @(
        @{ Description = 'Out-Null at the end of a pipeline'; Source = '$foo = Get-Foo | Where-Object { $_ -ne $null } | Out-Null'; Extent = 'Out-Null' }
        @{ Description = 'module-qualified Out-Null'; Source = '$foo = Get-Foo | Microsoft.PowerShell.Core\Out-Null'; Extent = 'Microsoft.PowerShell.Core\Out-Null' }
        @{ Description = 'success output redirected to null'; Source = '$foo = Get-Foo | Where-Object { $_ -ne $null } > $null'; Extent = '> $null' }
        @{ Description = 'success output redirected to a file'; Source = '$foo = Get-Foo > output.txt'; Extent = '> output.txt' }
        @{ Description = 'all streams redirected to a file'; Source = '$foo = Get-Foo *> output.txt'; Extent = '*> output.txt' }
        @{ Description = 'a void cast'; Source = '$foo = [void] (Get-Foo | Where-Object { $_ -ne $null })'; Extent = '[void]' }
        @{ Description = 'a parenthesized pipeline'; Source = '$foo = (Get-Foo | Out-Null)'; Extent = 'Out-Null' }
        @{ Description = 'a parenthesized redirection'; Source = '$foo = (Get-Foo > $null)'; Extent = '> $null' }
    ) {
        $Findings = @(Invoke-AssignmentWithoutSuccessOutputRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/AssignmentWithoutSuccessOutput'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].ViolationExtent.Text | Should -BeExactly $Extent
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report <Description>' -ForEach @(
        @{ Description = 'normal pipeline output'; Source = '$foo = Get-Foo | Where-Object { $_ -ne $null }' }
        @{ Description = 'an error stream redirect'; Source = '$foo = Get-Foo 2> $null' }
        @{ Description = 'errors merged into output'; Source = '$foo = Get-Foo | Out-Null 2>&1' }
        @{ Description = 'errors merged with redirected output'; Source = '$foo = Get-Foo 2>&1 > output.txt' }
        @{ Description = 'intentional assignment to null'; Source = '$null = Get-Foo | Out-Null' }
        @{ Description = 'compound assignment'; Source = '$foo += Get-Foo | Out-Null' }
        @{ Description = 'a subexpression with other output'; Source = '$foo = $(1; Get-Foo | Out-Null)' }
        @{ Description = 'a transformed pipeline'; Source = '$foo = Get-Foo | Out-Null | ForEach-Object { 1 }' }
        @{ Description = 'a locally shadowed function'; Source = 'function Out-Null { process { $_ } }; $foo = Get-Foo | Out-Null' }
        @{ Description = 'a locally shadowed alias'; Source = 'Set-Alias -Name Out-Null -Value Write-Output; $foo = Get-Foo | Out-Null' }
        @{ Description = 'a shadowing alias with an attached parameter value'; Source = 'Set-Alias -Name:Out-Null -Value Write-Output; $foo = Get-Foo | Out-Null' }
    ) {
        @(Invoke-AssignmentWithoutSuccessOutputRule -Source $Source) | Should -HaveCount 0
    }

    It 'still recognizes the qualified command when a function shadows its name' {
        $Source = 'function Out-Null { process { $_ } }; $foo = Get-Foo | Microsoft.PowerShell.Core\Out-Null'
        @(Invoke-AssignmentWithoutSuccessOutputRule -Source $Source) | Should -HaveCount 1
    }

    It 'reports each assignment once' {
        $Source = '$one = [void] (Get-Foo | Out-Null); $two = Get-Foo > $null'
        @(Invoke-AssignmentWithoutSuccessOutputRule -Source $Source) | Should -HaveCount 2
    }

    It 'honors nested-scriptblock traversal' {
        $Source = 'function Test-Example { $foo = Get-Foo | Out-Null }'
        @(Invoke-AssignmentWithoutSuccessOutputRule -Source $Source) | Should -HaveCount 0
        @(Invoke-AssignmentWithoutSuccessOutputRule -Source $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'provides metadata and coordinated findings' {
        $Details = Test-AssignmentWithoutSuccessOutput -Details
        $Details.Name | Should -Be 'AssignmentWithoutSuccessOutput'
        $Details.Category | Should -Be 'Correctness'
        $Details.Severity | Should -Be 'Warning'

        @(Find-Nitpick -IncludeRule Nitpick/AssignmentWithoutSuccessOutput) | Should -HaveCount 1
        $Findings = @(Start-Nitpicking -Script '$foo = Get-Foo | Out-Null' `
            -IncludeRule Nitpick/AssignmentWithoutSuccessOutput -Output Object -NoSummary)
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/AssignmentWithoutSuccessOutput'
    }

    It 'supports native suppression' {
        $Source = '$foo = Get-Foo | Out-Null # nitpick disable-line Nitpick/AssignmentWithoutSuccessOutput'
        @(Start-Nitpicking -Script $Source -IncludeRule Nitpick/AssignmentWithoutSuccessOutput `
            -Output Object -NoSummary) | Should -HaveCount 0
    }
}
