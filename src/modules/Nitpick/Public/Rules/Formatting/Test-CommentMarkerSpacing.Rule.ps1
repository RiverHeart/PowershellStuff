using namespace System.Collections
using namespace System.Management.Automation.Language
using module AstEditor

<#
.SYNOPSIS
    Finds line comments with a letter or digit immediately after the marker.

.DESCRIPTION
    Uses parser comment tokens and snapshot coordinates so hashes in strings,
    block comments, directives, and comment-based help are not treated as prose.
    Comments beginning with punctuation are left unchanged, including box borders.

.PARAMETER InputObject
    The complete source snapshot and parsed metadata to analyze.

.PARAMETER Context
    Optional invocation context. RuleBehavior.SearchNestedScriptBlocks controls
    traversal; without it, traversal is scope-local.

.PARAMETER Details
    Returns rule metadata without requiring a source document.

.EXAMPLE
    $Document = New-AstDocument -InputObject '#word'
    Test-CommentMarkerSpacing -InputObject $Document

    Returns one finding with a safe correction that inserts a space after #.
#>
function Test-CommentMarkerSpacing {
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
            Description = 'Detects line comments with a letter or digit immediately after the marker.'
            Severity = 'Information'
            Explanation = 'A space after the comment marker separates the marker from the comment text.'
        }
    }

    process {
        if ($Details) { return $Metadata }

        $Document = $InputObject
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
            if ($Comment.Text -notmatch '^#[\p{L}\p{Nd}]') { continue }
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
            $Corrections = @()

            if ($Document.Root.ParseErrors.Count -eq 0) {
                $InsertionExtent = New-AstScriptExtent `
                    -Document $Document `
                    -StartOffset ($Comment.StartOffset + 1) `
                    -EndOffset ($Comment.StartOffset + 1)

                $Edit = New-AstTextEdit `
                    -Extent $InsertionExtent `
                    -ReplacementText ' ' `
                    -Reason 'Insert a space after the line-comment marker.'

                $Corrections = @(
                    New-NitpickCorrection `
                        -TextEdit $Edit `
                        -FilePathOrContext $FilePath `
                        -Description 'Insert whitespace after the comment marker.' `
                        -RuleId $RuleId `
                        -Applicability Safe
                )
            }

            $ViolationExtent = New-AstScriptExtent `
                -Document $Document `
                -StartOffset $Comment.StartOffset `
                -EndOffset $Comment.EndOffset

            New-NitpickFinding `
                -RuleId $RuleId `
                -Message 'Add a space after the line-comment marker.' `
                -ViolationExtent $ViolationExtent `
                -Severity $Metadata.Severity `
                -Corrections $Corrections `
                -ScriptPath $FilePath `
                -Explanation $Metadata.Explanation
        }
    }
}
