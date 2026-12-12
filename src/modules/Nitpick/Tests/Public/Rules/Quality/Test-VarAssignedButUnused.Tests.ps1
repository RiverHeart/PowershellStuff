using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    function Invoke-VarAssignedButUnusedRule {
        param(
            [string] $Source,
            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty
        Test-VarAssignedButUnused -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $Recurse }
        }
    }
}

Describe 'Test-VarAssignedButUnused' {
    It 'reports a variable assigned but never used' {
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source '$Unused = 1')

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/VarAssignedButUnused'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].ViolationExtent.Text | Should -Be '$Unused'
        $Findings[0].Message | Should -Be "Variable 'Unused' is assigned but never used."
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report a read, including a read in a nested scriptblock' -ForEach @(
        @{ Label = 'same scope'; Source = '$Used = 1; Write-Output $Used' }
        @{ Label = 'right side'; Source = '$Used = $Used' }
        @{ Label = 'compound assignment'; Source = '$Used = 1; $Used += 2' }
        @{ Label = 'increment'; Source = '$Used = 1; $Used++' }
        @{ Label = 'nested scriptblock'; Source = '$Used = 1; & { Write-Output $Used }' }
        @{ Label = 'function body'; Source = '$Used = 1; function Get-Used { $Used }' }
    ) {
        @(Invoke-VarAssignedButUnusedRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'counts a ref output binding as use' {
        $Source = '$Value = 0; [int]::TryParse(''1'', [ref] $Value)'

        @(Invoke-VarAssignedButUnusedRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'ignores assignments to $null' {
        @(Invoke-VarAssignedButUnusedRule -Source '$null = Write-Output ''discarded''') |
            Should -BeNullOrEmpty
    }

    It 'excludes parameters, automatic variables, and externally shared scopes' {
        $Source = @'
param($DeclaredParameter)
$DeclaredParameter = 2
$_ = 1
$PSScriptRoot = 'changed'
$global:Shared = 1
$script:ModuleState = 2
$env:Feature = 'enabled'
'@

        @(Invoke-VarAssignedButUnusedRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'reports each unused assignment in its own lexical scope' {
        $Source = @'
$Outer = 1
function Test-Outer {
    $Inner = 2
}
'@

        $TopLevel = @(Invoke-VarAssignedButUnusedRule -Source $Source)
        $Recursive = @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true)

        $TopLevel | Should -HaveCount 1
        $TopLevel.ViolationExtent.Text | Should -Be '$Outer'
        $Recursive | Should -HaveCount 2
        $Recursive.ViolationExtent.Text | Should -Be @('$Outer', '$Inner')
    }

    It 'reports repeated unused assignments only at the first assignment' {
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source '$Unused = 1; $Unused = 2')

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.StartOffset | Should -Be 0
    }

    It 'does not let an outer use count for an inner assignment' {
        $Source = 'function Get-Inner { $Inner = 2 }; Write-Output $Inner'

        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$Inner'
    }

    It 'supports metadata, discovery, coordinated identity, and suppression' {
        $Details = Test-VarAssignedButUnused -Details
        $Details.Name | Should -Be 'VarAssignedButUnused'
        $Details.Category | Should -Be 'Quality'
        $Details.Severity | Should -Be 'Warning'
        @(Find-Nitpick -IncludeRule Nitpick/VarAssignedButUnused) |
            Should -HaveCount 1

        # nitpick disable-next-line Nitpick/LineLengthExceeded
        $Source = '$Unused = 1 # nitpick disable-line Nitpick/VarAssignedButUnused -- Reserved for a future step.'
        @(Start-Nitpicking -Script $Source `
            -IncludeRule Nitpick/VarAssignedButUnused `
            -Output Object -NoSummary) | Should -BeNullOrEmpty
    }
}
