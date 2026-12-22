using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../../../Nitpick.psd1') -Force -ErrorAction Stop
    . (Join-Path $PSScriptRoot '../../../../Private/Formatting/Get-NitpickCommentFormattingData.ps1')
    . (Join-Path $PSScriptRoot '../../../../Public/Rules/Formatting/Test-InlineCommentSpacing.Rule.ps1')
}

Describe 'Test-InlineCommentSpacing' {
    It 'adds enough spaces and normalizes tabs while preserving existing spaces' -ForEach @(
        @{ Label = 'no separator'; Source = '$Value = 1#note'; Expected = '$Value = 1  #note' }
        @{ Label = 'one space'; Source = '$Value = 1 # note'; Expected = '$Value = 1  # note' }
        @{ Label = 'extra spaces'; Source = '$Value = 1    # note'; Expected = '$Value = 1    # note'; Count = 0 }
        @{ Label = 'tab separator'; Source = '$Value = 1' + "`t" + '# note'; Expected = '$Value = 1  # note' }
        @{ Label = 'mixed separator'; Source = '$Value = 1 ' + "`t" + '  # note'; Expected = '$Value = 1     # note' }
        @{ Label = 'multiple tabs'; Source = '$Value = 1' + "`t`t" + '# note'; Expected = '$Value = 1    # note' }
    ) {
        $Document = New-AstDocument -InputObject $Source
        $Rule = New-Nitpick -Callable Test-InlineCommentSpacing
        $Findings = @($Rule.Invoke($Document))

        if ($Count -eq 0) {
            $Findings | Should -BeNullOrEmpty
            return
        }

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -BeExactly 'Nitpick/InlineCommentSpacing'
        $Findings[0].Corrections[0].Applicability | Should -Be 'Safe'
        $Proposal = Resolve-NitpickCorrectionProposal `
            -Document $Document `
            -Finding $Findings `
            -Rule $Rule

        $Proposal.CandidateText | Should -BeExactly $Expected
        $Proposal.CandidateFindings | Should -BeNullOrEmpty
        $Proposal.WasReanalyzed | Should -BeTrue
    }

    It 'ignores standalone comments, hashes in strings, block comments, and semantic directives' {
        $Source = @'
#standalone
$Literal = '#string'
$Value = 1  # ordinary
$Value = 2 # nitpick disable-line Nitpick/InlineCommentSpacing
$Value = 3 #requires -Version 5.1
Write-Output value <# block #> #region Example
'@
        $Document = New-AstDocument -InputObject $Source
        $Findings = @(Test-InlineCommentSpacing -InputObject $Document)

        $Findings | Should -HaveCount 0
    }

    It 'does not diagnose or edit escaped <Label> inside a meaningful token' -ForEach @(
        @{ Label = 'space'; Whitespace = ' ' }
        @{ Label = 'tab'; Whitespace = [string] [char] 9 }
    ) {
        $Source = 'Write-Output foo`' + $Whitespace + ' # note'
        $Document = New-AstDocument -InputObject $Source
        $ArgumentToken = @(
            Find-AstToken -Document $Document -Kind Generic -All |
                Where-Object { $_.Extent.Text -like 'foo*' }
        )

        $ArgumentToken | Should -HaveCount 1
        $ArgumentToken[0].Extent.Text | Should -BeExactly ('foo`' + $Whitespace)
        @(Test-InlineCommentSpacing -InputObject $Document) | Should -BeNullOrEmpty
        @(Test-CommentMarkerSpacing -InputObject $Document) | Should -BeNullOrEmpty
        @(Invoke-Expression $Source) | Should -BeExactly ('foo' + $Whitespace)
    }

    It 'finds and corrects nested-expression comments without matching the surrounding string' {
        $Source = '$Text = "literal #hash $($Value = 1' + "`t" + '#nested' + "`r`n" + ')"'
        $Document = New-AstDocument -InputObject $Source
        $Findings = @(Test-InlineCommentSpacing -InputObject $Document)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -BeExactly "`t"
        $Proposal = Resolve-NitpickCorrectionProposal `
            -Document $Document `
            -Finding $Findings `
            -Rule (New-Nitpick -Callable Test-InlineCommentSpacing)

        $Proposal.CandidateText | Should -BeExactly ('$Text = "literal #hash $($Value = 1  #nested' + "`r`n" + ')"')
        $Proposal.CandidateFindings | Should -BeNullOrEmpty
    }

    It 'applies both comment corrections on one line without overlapping their text edits' {
        $Source = '$Value = 1 #word'
        $Document = New-AstDocument -InputObject $Source
        $MarkerRule = New-Nitpick -Callable Test-CommentMarkerSpacing
        $InlineRule = New-Nitpick -Callable Test-InlineCommentSpacing
        $Findings = @(
            $MarkerRule.Invoke($Document)
            $InlineRule.Invoke($Document)
        )

        $Findings | Should -HaveCount 2
        $Proposal = Resolve-NitpickCorrectionProposal `
            -Document $Document `
            -Finding $Findings `
            -Rule @($MarkerRule, $InlineRule)

        $Proposal.AcceptedCorrections | Should -HaveCount 2
        $Proposal.SkippedCorrections | Should -BeNullOrEmpty
        $Proposal.CandidateText | Should -BeExactly '$Value = 1  # word'
        $Proposal.CandidateFindings | Should -BeNullOrEmpty

        $Result = @(
            Start-Nitpicking -Script $Source `
                -IncludeRule Nitpick/CommentMarkerSpacing,Nitpick/InlineCommentSpacing `
                -FixMode Apply -Output Object -NoSummary -ErrorAction Stop
        ) | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Result | Should -HaveCount 1
        $Result.Report.EffectiveText | Should -BeExactly '$Value = 1  # word'
        $Result.Application.AppliedCorrections | Should -HaveCount 2
    }

    It 'keeps changes inside a nested fragment and preserves CRLF line endings' {
        $Source = '#outside' + "`r`n" + '& {' + "`r`n" + '$Value = 1 #inner' + "`r`n" + '}'
        $Root = [Parser]::ParseInput($Source, [ref] $null, [ref] $null)
        $Nested = $Root.Find({
            param($Node)
            $Node -is [ScriptBlockAst] -and $Node.Parent -is [ScriptBlockExpressionAst]
        }, $true)
        $Document = New-AstDocument -InputObject $Nested
        $Findings = @(Test-InlineCommentSpacing -InputObject $Document)

        $Findings | Should -HaveCount 1
        $Proposal = Resolve-NitpickCorrectionProposal `
            -Document $Document `
            -Finding $Findings `
            -Rule (New-Nitpick -Callable Test-InlineCommentSpacing)

        $Proposal.CandidateText | Should -BeExactly ('#outside' + "`r`n" + '& {' + "`r`n" + '$Value = 1  #inner' + "`r`n" + '}')
    }

    It 'provides metadata and does not correct malformed snapshots' {
        $Details = Test-InlineCommentSpacing -Details
        $Details.Name | Should -BeExactly 'InlineCommentSpacing'
        $Details.Category | Should -BeExactly 'Formatting'

        $Document = New-AstDocument -InputObject 'if ($true) { Write-Output value #note'
        $Findings = @(Test-InlineCommentSpacing -InputObject $Document)
        $Findings | Should -HaveCount 1
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'respects scope-local traversal and nested fragment bounds' {
        $Source = '$Value = 1 #outer' + "`r`n" + '& {' + "`r`n" +
            '$Value = 2 #inner' + "`r`n" + '}'
        $Root = [Parser]::ParseInput($Source, [ref] $null, [ref] $null)
        $Nested = $Root.Find({
            param($Node)
            $Node -is [ScriptBlockAst] -and $Node.Parent -is [ScriptBlockExpressionAst]
        }, $true)
        $Document = New-AstDocument -InputObject $Root

        @(Test-InlineCommentSpacing -InputObject $Document) | Should -HaveCount 1
        @(Test-InlineCommentSpacing -InputObject $Document -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $true }
        }) | Should -HaveCount 2

        $Fragment = New-AstDocument -InputObject $Nested
        $Finding = @(Test-InlineCommentSpacing -InputObject $Fragment)
        $Finding | Should -HaveCount 1
        $Finding[0].ViolationExtent.StartOffset | Should -BeGreaterOrEqual $Nested.Extent.StartOffset
        $Finding[0].ViolationExtent.EndOffset | Should -BeLessOrEqual $Nested.Extent.EndOffset
    }

    It 'registers the rule, uses coordinator identity, and honors exact suppression' {
        (Test-InlineCommentSpacing -Details).Category | Should -BeExactly 'Formatting'
        @(Find-Nitpick -IncludeRule Nitpick/InlineCommentSpacing) | Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking -Script '$Value = 1 #note' -IncludeRule Nitpick/InlineCommentSpacing `
                -Output Object -NoSummary
        )
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -BeExactly 'Nitpick/InlineCommentSpacing'

        $Source = '$Value = 1 # nitpick disable-line Nitpick/InlineCommentSpacing'
        @(
            Start-Nitpicking -Script $Source -IncludeRule Nitpick/InlineCommentSpacing `
                -Output Object -NoSummary
        ) | Should -BeNullOrEmpty
    }
}
