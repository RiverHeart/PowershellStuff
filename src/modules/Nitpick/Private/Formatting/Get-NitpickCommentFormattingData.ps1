using namespace System.Management.Automation.Language
using module AstEditor

<#
.SYNOPSIS
    Collects formatting-relevant comment tokens from an AstDocument.

.DESCRIPTION
    Uses AstEditor's source-ordered, fragment-filtered token view so comments
    inside expandable-string subexpressions retain their snapshot coordinates.
    Marks comment-based help runs and directives that formatting rules must keep.

.PARAMETER Document
    The source snapshot and parsed metadata to inspect.

.NOTES
    Examples run in the Nitpick module's scope.

.EXAMPLE
    Get-NitpickCommentFormattingData -Document (New-AstDocument -InputObject '# note')

    Returns the comment token with its formatting exclusions.
#>
function Get-NitpickCommentFormattingData {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [AstDocument] $Document
    )

    $Comments = @(Find-AstToken -Document $Document -Kind Comment -All)
    $HelpCommentIndexes = @{}

    for ($Index = 0; $Index -lt $Comments.Count; $Index++) {
        # nitpick disable-next-line Nitpick/LineLengthExceeded
        if ($Comments[$Index].Extent.Text -notmatch '(?i)^#\s*\.(SYNOPSIS|DESCRIPTION|PARAMETER|EXAMPLE|INPUTS|OUTPUTS|NOTES|LINK|COMPONENT|ROLE|FUNCTIONALITY|REMOTEHELP)\b') {
            continue
        }

        $First = $Index

        while ($First -gt 0 -and
            $Comments[$First].Extent.StartLineNumber -
                $Comments[$First - 1].Extent.StartLineNumber -le 1
        ) {
            $First--
        }

        $Last = $Index

        while ($Last + 1 -lt $Comments.Count -and
            $Comments[$Last + 1].Extent.StartLineNumber -
                $Comments[$Last].Extent.StartLineNumber -le 1
        ) {
            $Last++
        }

        for ($HelpIndex = $First; $HelpIndex -le $Last; $HelpIndex++) {
            $HelpCommentIndexes[[string] $HelpIndex] = $true
        }
    }

    for ($Index = 0; $Index -lt $Comments.Count; $Index++) {
        $Comment = $Comments[$Index]
        $Text = $Comment.Extent.Text

        Write-Output ([pscustomobject]@{
            Token = $Comment
            StartOffset = $Comment.Extent.StartOffset
            EndOffset = $Comment.Extent.EndOffset
            StartLine = $Comment.Extent.StartLineNumber
            Text = $Text
            IsHelp = $HelpCommentIndexes.ContainsKey([string] $Index)
            # nitpick disable-next-line Nitpick/LineLengthExceeded
            IsSpecialForm = $Text -match '(?i)^#\s*(?:!|(?:requires|region|endregion|pragma|nullable|nitpick|PSScriptAnalyzer)\b)'
        })
    }
}
