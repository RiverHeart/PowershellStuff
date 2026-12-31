using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../../../Nitpick.psd1') -Force -ErrorAction Stop

    function Get-PascalCaseVariableNameTestAst {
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

Describe 'Test-PascalCaseVariableName' {
    It 'offers a safe atomic correction for alphanumeric variables and all their references' {
        $Source = '$myValue = 1; Write-Output $myValue'
        $Ast = Get-PascalCaseVariableNameTestAst $Source
        $Findings = @(Test-PascalCaseVariableName -ScriptBlockAst $Ast)

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/PascalCaseVariableName'
        $Findings[0].Corrections[0].Applicability | Should -Be 'Safe'
        $Findings[0].Corrections[0].TextEdits | Should -HaveCount 2

        $Rule = New-Nitpick -Callable Test-PascalCaseVariableName

        $Proposal = Resolve-NitpickCorrectionProposal `
            -Script $Source `
            -Finding $Findings `
            -Rule $Rule

        $Proposal.CandidateText | Should -BeExactly '$MyValue = 1; Write-Output $MyValue'
        $Proposal.CandidateFindings | Should -BeNullOrEmpty
    }

    It 'treats hyphens and underscores as delimiters and requires review for non-alphanumeric names' {
        $Source = '${my-variable} = 1; $my_variable = 2; ${my.value} = 3'
        $Ast = Get-PascalCaseVariableNameTestAst $Source
        $Findings = @(Test-PascalCaseVariableName -ScriptBlockAst $Ast)

        $Findings | Should -HaveCount 3

        $Replacements = @(
            $Findings | ForEach-Object {
                $_.Corrections[0].Applicability | Should -Be 'Review'
                $_.Corrections[0].TextEdits[0].ReplacementText
            }
        )

        $Replacements | Should -Contain '${MyVariable}'
        $Replacements | Should -Contain '$MyVariable'
        $Replacements | Should -Contain '${My.value}'
    }

    It 'preserves single-character variables, uppercase acronyms, automatic variables, and drive variables' {
        $Source = '$i = 1; $j = 2; $APIKey = 3; $URL = 4; $args; $input; $null; $env:path'

        $Findings = @(Test-PascalCaseVariableName -ScriptBlockAst (
            Get-PascalCaseVariableNameTestAst $Source
        ))

        $Findings | Should -BeNullOrEmpty
    }

    It 'preserves preference variables regardless of casing and scope' {
        $Source = '$informationpreference; $local:outputencoding; $private:warningpreference; $myValue'

        $Findings = @(Test-PascalCaseVariableName -ScriptBlockAst (
            Get-PascalCaseVariableNameTestAst $Source
        ))

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$myValue'
    }

    It 'respects scope-local and nested scriptblock traversal' {
        $Ast = Get-PascalCaseVariableNameTestAst '$outerName = 1; & { $innerName = 2 }'

        @(Test-PascalCaseVariableName -ScriptBlockAst $Ast) | Should -HaveCount 1

        $Recursive = @(Test-PascalCaseVariableName -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $true }
        })

        $Recursive | Should -HaveCount 2
    }

    It 'is opt-in by default but remains discoverable and explicitly selectable' {
        $Details = Test-PascalCaseVariableName -Details
        $Details.Name | Should -Be 'PascalCaseVariableName'
        $Details.Category | Should -Be 'Style'
        $Details.Severity | Should -Be 'Information'
        $Details.Enabled | Should -BeFalse

        @(Find-Nitpick -IncludeRule 'Nitpick/PascalCaseVariableName') | Should -HaveCount 1
        $Source = '$myValue = 1; Write-Output $myValue'
        $DefaultFindings = @(Start-Nitpicking -Script $Source -ConfigData @{} -Output Object -NoSummary)
        $DefaultFindings.RuleId | Should -Not -Contain 'Nitpick/PascalCaseVariableName'

        $ExplicitFindings = @(Start-Nitpicking `
            -Script $Source `
            -ConfigData @{} `
            -IncludeRule 'Nitpick/PascalCaseVariableName' `
            -Output Object `
            -NoSummary)

        $ExplicitFindings | Should -HaveCount 1
        $ExplicitFindings[0].RuleId | Should -Be 'Nitpick/PascalCaseVariableName'
        $ExplicitFindings[0].Corrections[0].RuleId | Should -Be 'Nitpick/PascalCaseVariableName'
    }

    It 'supports exact qualified suppression during coordinated execution' {
        $Source = '$myValue = 1 # nitpick disable-line Nitpick/PascalCaseVariableName'

        $Findings = @(Start-Nitpicking `
            -Script $Source `
            -IncludeRule 'Nitpick/PascalCaseVariableName' `
            -Output Object `
            -NoSummary)

        $Findings | Should -BeNullOrEmpty
    }
}
