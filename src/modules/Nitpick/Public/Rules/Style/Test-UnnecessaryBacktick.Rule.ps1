using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects line-continuation backticks immediately before a closing brace.

.DESCRIPTION
    Reports a continuation backtick at the end of a line when the next
    non-whitespace character is a closing brace. The completed statement can end
    at the newline without an explicit continuation.

.PARAMETER Context
    Optional invocation data. RuleBehavior.SearchNestedScriptBlocks controls traversal.
    Without this setting, traversal is scope-local.

.EXAMPLE
    Test-UnnecessaryBacktick -ScriptBlockAst {
        & {
            Write-Output 'value' `
        }
    }.Ast
#>
function Test-UnnecessaryBacktick {
    [CmdletBinding(DefaultParameterSetName='ScriptBlockAst')]
    [OutputType('NitpickFinding', 'PSCustomObject')]
    param(
        [Parameter(Mandatory, ParameterSetName='ScriptBlockAst')]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst] $ScriptBlockAst,

        [Parameter(ParameterSetName='ScriptBlockAst')]
        [IDictionary] $Context,

        [Parameter(Mandatory, ParameterSetName='Details')]
        [switch] $Details
    )

    begin {
        $Command = $PSCmdlet.MyInvocation.MyCommand
        $RuleName = if ($Command.Noun) { $Command.Noun } else { $Command.Name }
        $RuleId = "Nitpick/$RuleName"
        $Metadata = [pscustomobject]@{
            Name = $RuleName
            CommandName = $Command.Name
            Category = 'Style'
            Description = 'Detects unnecessary line-continuation backticks before closing braces.'
            Severity = 'Information'
            Explanation = 'The newline already ends a completed statement before its closing brace.'
        }

        $Behavior = $Context.RuleBehavior
        $ShouldRecurse =
            if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
            else { $Behavior.SearchNestedScriptBlocks }
    }

    process {
        if ($Details) { return $Metadata }

        try {
            $Document = New-AstDocument -InputObject $ScriptBlockAst
            $Source = $Document.OriginalText
            $Tokens = $Document.Root.Tokens
            $ScriptBlocks = @($ScriptBlockAst.FindAll({
                param($Node)
                $Node -is [ScriptBlockAst]
            }, $true))
            $BacktickCandidates = [regex]::Matches(
                $Source,
                '(?<ticks>`+)(?<newline>\r\n|\n|\r)[ \t]*(?<close>\})'
            )

            foreach ($Candidate in $BacktickCandidates) {
                $Ticks = $Candidate.Groups['ticks']
                if ($Ticks.Length % 2 -eq 0) { continue }

                $BacktickOffset = $Ticks.Index + $Ticks.Length - 1
                $ClosingBraceOffset = $Candidate.Groups['close'].Index
                if ($BacktickOffset -lt $ScriptBlockAst.Extent.StartOffset -or
                    $ClosingBraceOffset -ge $ScriptBlockAst.Extent.EndOffset
                ) {
                    continue
                }

                $IsTokenContent = $false
                foreach ($Token in $Tokens) {
                    if ($Token.Kind -ne [TokenKind]::LineContinuation -and
                        $BacktickOffset -ge $Token.Extent.StartOffset -and
                        $BacktickOffset -lt $Token.Extent.EndOffset
                    ) {
                        $IsTokenContent = $true
                        break
                    }
                }
                if ($IsTokenContent) { continue }

                $HasClosingBraceToken = $false
                foreach ($Token in $Tokens) {
                    if ($Token.Kind -eq [TokenKind]::RCurly -and
                        $Token.Extent.StartOffset -eq $ClosingBraceOffset
                    ) {
                        $HasClosingBraceToken = $true
                        break
                    }
                }
                if (-not $HasClosingBraceToken) { continue }

                $Owner = $null
                foreach ($Scope in $ScriptBlocks) {
                    if ($BacktickOffset -ge $Scope.Extent.StartOffset -and
                        $ClosingBraceOffset -lt $Scope.Extent.EndOffset -and
                        ($null -eq $Owner -or
                            $Scope.Extent.EndOffset - $Scope.Extent.StartOffset -lt
                                $Owner.Extent.EndOffset - $Owner.Extent.StartOffset)
                    ) {
                        $Owner = $Scope
                    }
                }
                if ($null -eq $Owner) { continue }
                if (-not $ShouldRecurse -and
                    -not [object]::ReferenceEquals($Owner, $ScriptBlockAst)
                ) {
                    continue
                }

                $ViolationExtent = New-AstScriptExtent `
                    -Document $Document `
                    -StartOffset $BacktickOffset `
                    -EndOffset ($BacktickOffset + 1)
                $Description = 'Remove the unnecessary line-continuation backtick.'
                $FilePath = if ($ScriptBlockAst.Extent.File) {
                    $ScriptBlockAst.Extent.File
                } else {
                    '<ScriptBlock>'
                }
                $Corrections = @()

                if ($Document.Root.ParseErrors.Count -eq 0) {
                    $Edit = New-AstTextEdit `
                        -Extent $ViolationExtent `
                        -ReplacementText '' `
                        -Reason $Description

                    $Corrections = @(
                        New-NitpickCorrection `
                            -TextEdit $Edit `
                            -FilePathOrContext $FilePath `
                            -Description $Description `
                            -RuleId $RuleId `
                            -Applicability Safe
                    )
                }

                New-NitpickFinding `
                    -RuleId $RuleId `
                    -Message 'Remove the unnecessary line-continuation backtick before the closing brace.' `
                    -ViolationExtent $ViolationExtent `
                    -Severity $Metadata.Severity `
                    -Corrections $Corrections `
                    -ScriptPath $FilePath `
                    -Explanation $Metadata.Explanation
            }
        } catch {
            $PSCmdlet.ThrowTerminatingError($_)
        }
    }
}
