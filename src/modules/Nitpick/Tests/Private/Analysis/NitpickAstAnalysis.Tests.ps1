using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module -Name (Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1') -Force
}

AfterAll {
    Remove-Module -Name Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'Nitpick AST analysis helpers' {
    It 'unwraps transparent expression nodes but preserves observable pipelines' {
        InModuleScope Nitpick {
            $Tokens = $null
            $Errors = $null
            $Ast = [Parser]::ParseInput(
                "(($`Value))",
                [ref] $Tokens,
                [ref] $Errors
            )
            $Node = Resolve-NitpickExpressionAst $Ast.EndBlock.Statements[0]
            $Node | Should -BeOfType ([VariableExpressionAst])

            $Ast = [Parser]::ParseInput(
                '($Value | Write-Output)',
                [ref] $Tokens,
                [ref] $Errors
            )
            $Node = Resolve-NitpickExpressionAst $Ast.EndBlock.Statements[0]
            $Node | Should -BeOfType ([PipelineAst])
        }
    }

    It 'infers supported expression and variable types' {
        InModuleScope Nitpick {
            $Tokens = $null
            $Errors = $null
            $Ast = [Parser]::ParseInput(
                @'
param([System.Collections.ArrayList] $Items)
$Items.Add('value')
$Builder = [System.Text.StringBuilder]::new()
$Builder.Append('value').AppendLine()
'@,
                [ref] $Tokens,
                [ref] $Errors
            )

            $Items = $Ast.Find({
                param($Node)
                $Node -is [VariableExpressionAst] -and
                    $Node.VariablePath.UserPath -eq 'Items'
            }, $true)
            Get-NitpickExpressionStaticType -InputObject $Items -Scope $Ast |
                Should -Be ([System.Collections.ArrayList])

            $Call = $Ast.EndBlock.Statements[2]
            Get-NitpickExpressionStaticType -InputObject $Call -Scope $Ast |
                Should -Be ([System.Text.StringBuilder])
        }
    }

    It 'rejects variables with unknown or conflicting assignments' {
        InModuleScope Nitpick {
            $Tokens = $null
            $Errors = $null
            $Ast = [Parser]::ParseInput(
                @'
param([System.Text.StringBuilder] $Builder)
$Builder = Get-Builder
'@,
                [ref] $Tokens,
                [ref] $Errors
            )
            $Variable = $Ast.Find({
                param($Node)
                $Node -is [VariableExpressionAst] -and
                    $Node.VariablePath.UserPath -eq 'Builder'
            }, $true)

            Get-NitpickExpressionStaticType -InputObject $Variable -Scope $Ast |
                Should -BeNullOrEmpty
        }
    }
}
