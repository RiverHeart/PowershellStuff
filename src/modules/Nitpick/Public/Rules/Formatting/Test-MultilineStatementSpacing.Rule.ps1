using namespace System.Collections
using namespace System.Collections.Generic
using namespace System.Management.Automation.Language
using module AstEditor

<#
.SYNOPSIS
    Finds neighboring statements without a visual break around multiline statements.

.DESCRIPTION
    Requires a blank line between neighboring statements when either spans multiple
    physical lines, including a multiline param block before its first statement.
    Comments preceding the next statement remain attached to it. Same-line
    statements and existing blank lines are left unchanged.

.PARAMETER InputObject
    The source snapshot and parsed metadata to analyze.

.PARAMETER Context
    Optional invocation context. RuleBehavior.SearchNestedScriptBlocks controls
    whether nested scriptblock scopes are analyzed.

.PARAMETER Details
    Returns rule metadata instead of analyzing a document.

.EXAMPLE
    Test-MultilineStatementSpacing `
        -InputObject (New-AstDocument -InputObject "if (`$true) {`n    1`n}`n2")

    Reports the missing blank line before the final statement.
#>
function Test-MultilineStatementSpacing {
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
        $Metadata = @{
            Name = 'MultilineStatementSpacing'
            CommandName = $PSCmdlet.MyInvocation.MyCommand.Name
            Category = 'Formatting'
            Description = 'Detects missing blank lines around multiline statements.'
            Severity = 'Information'
            Explanation = 'Blank lines separate multiline statements from neighboring statements.'
        }
        $RuleId = 'Nitpick/MultilineStatementSpacing'
    }

    process {
        if ($Details) { return $Metadata }

        $Document = $InputObject
        $Text = $Document.OriginalText
        $Recurse = $Context.RuleBehavior.SearchNestedScriptBlocks -eq $true
        $Blocks = @($Document.Ast.FindAll({
            param($Node)

            $Node -is [NamedBlockAst] -or $Node -is [StatementBlockAst]
        }, $true))

        $FilePath = if ($Document.Ast.Extent.File) { $Document.Ast.Extent.File } else { '<ScriptBlock>' }

        foreach ($Block in $Blocks) {
            if (-not $Recurse) {
                $Ancestor = $Block.Parent

                while ($null -ne $Ancestor -and
                    -not [object]::ReferenceEquals($Ancestor, $Document.Ast)
                ) {
                    if ($Ancestor -is [ScriptBlockAst]) { break }
                    $Ancestor = $Ancestor.Parent
                }

                if (-not [object]::ReferenceEquals($Ancestor, $Document.Ast)) { continue }
            }

            $Statements = [List[object]]::new()

            if ($Block -is [NamedBlockAst] -and $Block.Unnamed -and
                $Block.Parent -is [ScriptBlockAst] -and $Block.Parent.ParamBlock
            ) {
                $Statements.Add($Block.Parent.ParamBlock)
            }

            foreach ($Statement in $Block.Statements) {
                $Statements.Add($Statement)
            }

            for ($Index = 1; $Index -lt $Statements.Count; $Index++) {
                $Previous = $Statements[$Index - 1].Extent
                $Next = $Statements[$Index].Extent

                if (($Previous.StartLineNumber -eq $Previous.EndLineNumber -and
                    $Next.StartLineNumber -eq $Next.EndLineNumber) -or
                    $Previous.EndLineNumber -ge $Next.StartLineNumber
                ) {
                    continue
                }

                $Gap = $Text.Substring($Previous.EndOffset, $Next.StartOffset - $Previous.EndOffset)
                $Comments = @($Document.Tokens | Where-Object {
                    $_.Kind -eq [TokenKind]::Comment -and
                    $_.Extent.StartOffset -ge $Previous.EndOffset -and
                    $_.Extent.EndOffset -le $Next.StartOffset
                })

                $HasBlankLine = $false

                # Check for blank lines between statements, ignoring comments
                foreach ($Match in [regex]::Matches($Gap, '(?<NewLine>\r\n|\r(?!\n)|(?<!\r)\n)[ \t]*(?:\r\n|\r(?!\n)|(?<!\r)\n)')) {
                    $BlankOffset = $Previous.EndOffset + $Match.Index + $Match.Groups['NewLine'].Length
                    $InsideComment = @($Comments | Where-Object {
                        $_.Extent.StartOffset -le $BlankOffset -and
                        $_.Extent.EndOffset -gt $BlankOffset
                    }).Count -gt 0

                    if (-not $InsideComment) {
                        $HasBlankLine = $true
                        break
                    }
                }

                if ($HasBlankLine) { continue }

                $Cursor = $Previous.EndOffset
                $InsertOffset = $Next.StartOffset - $Next.StartColumnNumber + 1
                $SafeGap = $true

                foreach ($Comment in $Comments) {
                    if ($Text.Substring($Cursor, $Comment.Extent.StartOffset - $Cursor) -match '\S') {
                        $SafeGap = $false
                        break
                    }

                    $LineStart = $Comment.Extent.StartOffset - $Comment.Extent.StartColumnNumber + 1

                    if ($Comment.Extent.StartLineNumber -gt $Previous.EndLineNumber -and
                        $Text.Substring($LineStart, $Comment.Extent.StartOffset - $LineStart) -notmatch '\S') {
                        $InsertOffset = [Math]::Min($InsertOffset, $LineStart)
                    }

                    $Cursor = $Comment.Extent.EndOffset
                }

                if (-not $SafeGap -or
                    $Text.Substring($Cursor, $Next.StartOffset - $Cursor) -match '\S'
                ) {
                    continue
                }

                if ($Document.IsFragment -and
                    $InsertOffset -lt $Document.Ast.Extent.StartOffset
                ) {
                    continue
                }

                if ($Gap -notmatch '\r\n|\r|\n') { continue }

                $Corrections = @()
                $NewLine = $Matches[0]
                $Extent = New-AstScriptExtent `
                    -Document $Document `
                    -StartOffset $InsertOffset `
                    -EndOffset $InsertOffset

                if ($Document.Root.ParseErrors.Count -eq 0) {
                    $Edit = New-AstTextEdit `
                        -Extent $Extent `
                        -ReplacementText $NewLine `
                        -Reason 'Separate multiline statements.'

                    $Corrections = @(New-NitpickCorrection `
                        -TextEdit $Edit `
                        -FilePathOrContext $FilePath `
                        -Description 'Insert a blank line.' `
                        -RuleId $RuleId `
                        -Applicability Safe)
                }

                New-NitpickFinding `
                    -RuleId $RuleId -Message 'Separate multiline statements with a blank line.' `
                    -ViolationExtent $Next `
                    -Severity Information `
                    -Corrections $Corrections `
                    -ScriptPath $FilePath `
                    -Explanation $Metadata.Explanation
            }
        }
    }
}
