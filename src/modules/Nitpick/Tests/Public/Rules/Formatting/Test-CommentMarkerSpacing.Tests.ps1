using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../../../Nitpick.psd1') -Force -ErrorAction Stop
    . (Join-Path $PSScriptRoot '../../../../Private/Formatting/Get-NitpickCommentFormattingData.ps1')
    . (Join-Path $PSScriptRoot '../../../../Public/Rules/Formatting/Test-CommentMarkerSpacing.Rule.ps1')
}

Describe 'Test-CommentMarkerSpacing' {
    It 'adds one space to ordinary line comments and reanalyzes the candidate' {
        $NewLine = "`r`n"
        $Source = '#word' + $NewLine + '$Value = 1 #inline' + $NewLine +
            '#-punctuation' + $NewLine + '# already spaced'
        $Document = New-AstDocument -InputObject $Source
        $Rule = New-Nitpick -Callable Test-CommentMarkerSpacing

        $Findings = @($Rule.Invoke($Document))

        $Findings | Should -HaveCount 3
        $Findings[0].RuleId | Should -BeExactly 'Nitpick/CommentMarkerSpacing'
        $Findings[0].Corrections[0].Applicability | Should -Be 'Safe'
        $Findings[1].ViolationExtent.Text | Should -BeExactly '#inline'

        $Proposal = Resolve-NitpickCorrectionProposal `
            -Document $Document `
            -Finding $Findings `
            -Rule $Rule

        $Proposal.CandidateText | Should -BeExactly (
            '# word' + $NewLine + '$Value = 1 # inline' + $NewLine +
            '# -punctuation' + $NewLine + '# already spaced'
        )
        $Proposal.CandidateFindings | Should -HaveCount 0
        $Proposal.WasReanalyzed | Should -BeTrue
    }

    It 'ignores strings, shell directives, block comments, comment-based help, and suppression directives' {
        $Source = @'
$Literal = '#string'
#!/usr/bin/pwsh
#requires -Version 5.1
#region Example
#endregion
<#
#word
#>
# .SYNOPSIS
#word
function Get-Value { }
$Value = 1 # nitpick disable-line Nitpick/CommentMarkerSpacing
'@
        $Document = New-AstDocument -InputObject $Source

        @(Test-CommentMarkerSpacing -InputObject $Document) | Should -BeNullOrEmpty
    }

    It 'finds comments inside nested expandable-string expressions but not literal hashes' {
        $Source = '$Text = "literal #hash $($Value = 1 #nested' + "`r`n" + ')"'
        $Document = New-AstDocument -InputObject $Source
        $Findings = @(Test-CommentMarkerSpacing -InputObject $Document)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -BeExactly '#nested'

        $Proposal = Resolve-NitpickCorrectionProposal `
            -Document $Document `
            -Finding $Findings `
            -Rule (New-Nitpick -Callable Test-CommentMarkerSpacing)

        $Proposal.CandidateText | Should -BeExactly ('$Text = "literal #hash $($Value = 1 # nested' + "`r`n" + ')"')
        $Proposal.CandidateFindings | Should -BeNullOrEmpty
    }

    It 'respects scope-local traversal and fragment boundaries' {
        $Source = '#outer' + "`r`n" + '& {' + "`r`n" + '#inner' + "`r`n" + '}'
        $Root = [Parser]::ParseInput($Source, [ref] $null, [ref] $null)
        $Nested = $Root.Find({
            param($Node)
            $Node -is [ScriptBlockAst] -and $Node.Parent -is [ScriptBlockExpressionAst]
        }, $true)

        @(Test-CommentMarkerSpacing -InputObject (New-AstDocument -InputObject $Root)) |
            Should -HaveCount 1
        @(Test-CommentMarkerSpacing `
            -InputObject (New-AstDocument -InputObject $Root) `
            -Context @{ RuleBehavior = @{ SearchNestedScriptBlocks = $true } }) |
            Should -HaveCount 2

        $FragmentDocument = New-AstDocument -InputObject $Nested
        $FragmentFindings = @(Test-CommentMarkerSpacing -InputObject $FragmentDocument)
        $FragmentFindings | Should -HaveCount 1
        $FragmentFindings[0].ViolationExtent.StartLineNumber | Should -Be 3
    }

    It 'provides the Formatting metadata and omits corrections for malformed snapshots' {
        $Details = Test-CommentMarkerSpacing -Details
        $Details.Name | Should -BeExactly 'CommentMarkerSpacing'
        $Details.Category | Should -BeExactly 'Formatting'

        $Document = New-AstDocument -InputObject 'if ( #word'
        $Findings = @(Test-CommentMarkerSpacing -InputObject $Document)
        $Findings | Should -HaveCount 1
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'registers the rule, uses coordinator identity, and honors exact suppression' {
        (Test-CommentMarkerSpacing -Details).Category | Should -BeExactly 'Formatting'
        @(Find-Nitpick -IncludeRule Nitpick/CommentMarkerSpacing) | Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking -Script '#word' -IncludeRule Nitpick/CommentMarkerSpacing `
                -Output Object -NoSummary
        )
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -BeExactly 'Nitpick/CommentMarkerSpacing'

        $Source = "# nitpick disable-next-line Nitpick/CommentMarkerSpacing`n#word"
        @(
            Start-Nitpicking -Script $Source -IncludeRule Nitpick/CommentMarkerSpacing `
                -Output Object -NoSummary
        ) | Should -BeNullOrEmpty
    }
}
