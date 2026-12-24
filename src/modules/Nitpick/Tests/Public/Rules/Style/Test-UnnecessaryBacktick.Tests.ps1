using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../../../Nitpick.psd1') -Force -ErrorAction Stop

    function Get-TestScriptBlockAst {
        param(
            [Parameter(Mandatory)]
            [string] $Source
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty
        return $Ast
    }
}

Describe 'Test-UnnecessaryBacktick' {
    It 'reports the continuation before a closing brace and proposes its removal' {
        $Source = @'
& {
    Write-Output 'value' `
}
'@
        $Ast = Get-TestScriptBlockAst $Source
        $NestedAst = $Ast.Find({
            param($Node)
            $Node -is [ScriptBlockAst] -and $Node.Parent -is [ScriptBlockExpressionAst]
        }, $true)

        $Document = New-AstDocument -InputObject $NestedAst
        $Finding = @(Test-UnnecessaryBacktick -ScriptBlockAst $NestedAst)

        $Finding | Should -HaveCount 1
        $Finding[0].RuleId | Should -Be 'Nitpick/UnnecessaryBacktick'
        $Finding[0].Severity | Should -Be 'Information'
        $Finding[0].ViolationExtent.Text | Should -Be '`'
        $Finding[0].Corrections | Should -HaveCount 1
        $Finding[0].Corrections[0].Applicability | Should -Be 'Safe'

        $Rule = New-Nitpick -Callable Test-UnnecessaryBacktick
        $Proposal = Resolve-NitpickCorrectionProposal `
            -Document $Document `
            -Finding $Finding `
            -Rule $Rule

        $Proposal.CandidateText | Should -BeExactly $Source.Replace([string][char] 96, '')
        $Proposal.CandidateFindings | Should -BeNullOrEmpty
    }

    It 'handles CRLF before a closing brace' {
        $Source = @'
& {
    Write-Output 'value' `
}
'@
        $Source = [regex]::Replace($Source, '\r?\n', "`r`n")
        $Ast = Get-TestScriptBlockAst $Source
        $NestedAst = $Ast.Find({
            param($Node)
            $Node -is [ScriptBlockAst] -and $Node.Parent -is [ScriptBlockExpressionAst]
        }, $true)

        @(Test-UnnecessaryBacktick -ScriptBlockAst $NestedAst) | Should -HaveCount 1
    }

    It 'does not report backticks inside comments or strings' {
        $Source = @'
& {
    Write-Output 'value' # keep `
}
& {
    Write-Output "value `
}"
}
'@
        $Ast = Get-TestScriptBlockAst $Source

        @(Test-UnnecessaryBacktick -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $true }
        }) | Should -BeNullOrEmpty
    }

    It 'does not report a necessary continuation before another token' {
        $Source = @'
& {
    Write-Output `
        'value'
}
'@
        $Ast = Get-TestScriptBlockAst $Source

        @(Test-UnnecessaryBacktick -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $true }
        }) | Should -BeNullOrEmpty
    }

    It 'respects nested scriptblock traversal' {
        $Source = @'
& {
    & {
        Write-Output 'nested' `
    }
}
'@
        $Ast = Get-TestScriptBlockAst $Source

        @(Test-UnnecessaryBacktick -ScriptBlockAst $Ast) | Should -BeNullOrEmpty
        @(Test-UnnecessaryBacktick -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $true }
        }) | Should -HaveCount 1
    }

    It 'provides metadata without requiring an AST' {
        $Details = Test-UnnecessaryBacktick -Details

        $Details.Name | Should -Be 'UnnecessaryBacktick'
        $Details.Category | Should -Be 'Style'
        $Details.Severity | Should -Be 'Information'
    }

    It 'is discoverable, uses coordinated identity, and respects qualified suppression' {
        $Rule = @(Find-Nitpick -IncludeRule 'Nitpick/UnnecessaryBacktick')
        $Rule | Should -HaveCount 1

        $Source = @'
& {
    Write-Output 'value' `
}
'@
        $Ast = Get-TestScriptBlockAst $Source
        $Findings = @($Rule[0].Invoke($Ast))

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/UnnecessaryBacktick'
        $Findings[0].Corrections[0].RuleId | Should -Be 'Nitpick/UnnecessaryBacktick'

        $SuppressedSource = @'
& {
    # nitpick disable-next-line Nitpick/UnnecessaryBacktick
    Write-Output 'value' `
}
'@
        $Suppressed = @(Start-Nitpicking `
            -Script $SuppressedSource `
            -IncludeRule 'Nitpick/UnnecessaryBacktick' `
            -Output Object `
            -NoSummary)
        $Suppressed | Should -BeNullOrEmpty
    }
}
