using namespace System.Collections
using namespace System.Management.Automation.Language
using module AstEditor

<#
.SYNOPSIS
    Finds inline comments without a two-space separator.

.DESCRIPTION
    Normalizes tabs in the code-to-comment separator to two spaces each while
    preserving existing spaces, using parser comment tokens and snapshot extents.

.PARAMETER InputObject
    The complete source snapshot and parsed metadata to analyze.

.PARAMETER Context
    Optional invocation context. RuleBehavior.SearchNestedScriptBlocks controls
    traversal; without it, traversal is scope-local.

.PARAMETER Details
    Returns rule metadata without requiring a source document.

.EXAMPLE
    $Document = New-AstDocument -InputObject '$Value = 1 # note'
    Test-InlineCommentSpacing -InputObject $Document

    Returns one finding with a safe correction adding the second separator space.
#>
function Test-InlineCommentSpacing {
    [CmdletBinding(DefaultParameterSetName='Document')]
    [OutputType([object[]], [hashtable])]
    param(
        [Parameter(Mandatory,ParameterSetName='Document',ValueFromPipeline)]
        [AstDocument] $InputObject,

        [Parameter(ParameterSetName='Document')]
        [IDictionary] $Context,

        [Parameter(Mandatory,ParameterSetName='Details')]
        [switch] $Details
    )

    begin {
        $Command = $PSCmdlet.MyInvocation.MyCommand
        $RuleName = if ($Command.Noun) { $Command.Noun } else { $Command.Name }
        $RuleId = "Nitpick/$RuleName"
        $Metadata = [pscustomobject]@{
            Name = $RuleName
            CommandName = $Command.Name
            Category = 'Formatting'
            Description = 'Detects inline comments without a two-space separator.'
            Severity = 'Information'
            Explanation = 'Two spaces distinguish an inline comment from the code on its line.'
        }
    }

    process {
        if ($Details) { return $Metadata }

        $Document = $InputObject
        $Text = $Document.OriginalText
        $FragmentStart = if ($Document.IsFragment) { $Document.Ast.Extent.StartOffset } else { 0 }
        $ShouldRecurse = $Context.RuleBehavior.SearchNestedScriptBlocks -eq $true

        $NestedScopes = if ($ShouldRecurse) {
            @()
        } else {
            @($Document.Ast.FindAll({
                param($Node)
                $Node -is [ScriptBlockAst] -and
                -not [object]::ReferenceEquals($Node, $Document.Ast)
            }, $true))
        }

        $FilePath = if ($Document.Ast.Extent.File) {
            $Document.Ast.Extent.File
        } else {
            '<ScriptBlock>'
        }

        $Comments = @(Get-NitpickCommentFormattingData -Document $Document)

        for ($Index = 0; $Index -lt $Comments.Count; $Index++) {
            $Comment = $Comments[$Index]
            if ($Comment.Text -notmatch '^#') { continue }
            if ($Comment.IsSpecialForm -or $Comment.IsHelp) { continue }

            $IsNested = $false

            foreach ($Scope in $NestedScopes) {
                if ($Scope.Extent.StartOffset -le $Comment.StartOffset -and
                    $Comment.StartOffset -lt $Scope.Extent.EndOffset
                ) {
                    $IsNested = $true
                    break
                }
            }

            if ($IsNested) { continue }
            $LineStart = $Comment.StartOffset

            while ($LineStart -gt $FragmentStart -and
                $Text[$LineStart - 1] -notin [char] 10, [char] 13
            ) {
                $LineStart--
            }

            $LineStart = [Math]::Max($LineStart, $FragmentStart)
            $SeparatorStart = $Comment.StartOffset

            while ($SeparatorStart -gt $LineStart -and
                $Text[$SeparatorStart - 1] -in [char] 32, [char] 9
            ) {
                $SeparatorStart--
            }

            $Prefix = $Text.Substring($LineStart, $SeparatorStart - $LineStart)
            if ($Prefix -match '^[ \t]*$') { continue }

            $OverlappingToken = $Document.Tokens | Where-Object {
                $_ -isnot [StringExpandableToken] -and
                $_.Kind -notin 'Comment', 'NewLine', 'EndOfInput' -and
                $_.Extent.StartOffset -lt $Comment.StartOffset -and
                $_.Extent.EndOffset -gt $SeparatorStart
            } | Select-Object -First 1

            if ($OverlappingToken) { continue }

            $Separator = $Text.Substring(
                $SeparatorStart,
                $Comment.StartOffset - $SeparatorStart
            )

            $NormalizedSeparator = $Separator.Replace("`t", '  ')

            if ($NormalizedSeparator.Length -lt 2) {
                $NormalizedSeparator += ' ' * (2 - $NormalizedSeparator.Length)
            }

            if ($Separator -notmatch "`t" -and $Separator.Length -ge 2) { continue }

            $Corrections = @()

            if ($Document.Root.ParseErrors.Count -eq 0) {
                $ViolationExtent = New-AstScriptExtent `
                    -Document $Document `
                    -StartOffset $SeparatorStart `
                    -EndOffset $Comment.StartOffset

                $Edit = New-AstTextEdit `
                    -Extent $ViolationExtent `
                    -ReplacementText $NormalizedSeparator `
                    -Reason 'Use at least two spaces before an inline comment and replace separator tabs.'

                $Corrections = @(
                    New-NitpickCorrection `
                        -TextEdit $Edit `
                        -FilePathOrContext $FilePath `
                        -Description 'Normalize the inline-comment separator.' `
                        -RuleId $RuleId `
                        -Applicability Safe
                )
            }

            $FindingExtent = New-AstScriptExtent `
                -Document $Document `
                -StartOffset $SeparatorStart `
                -EndOffset $Comment.StartOffset

            New-NitpickFinding `
                -RuleId $RuleId `
                -Message 'Use at least two spaces before an inline comment; tabs in the separator become two spaces each.' `
                -ViolationExtent $FindingExtent `
                -Severity $Metadata.Severity `
                -Corrections $Corrections `
                -ScriptPath $FilePath `
                -Explanation $Metadata.Explanation
        }
    }
}
