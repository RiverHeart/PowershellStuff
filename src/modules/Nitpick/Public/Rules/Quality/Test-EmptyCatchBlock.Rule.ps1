using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects catch blocks that contain no statements.

.DESCRIPTION
    Reports catch blocks that swallow an error without recovery, logging,
    rethrowing, or another explicit action. Comments and whitespace do not make
    a catch block executable.

    Findings are diagnostic-only. An intentionally ignored error should be
    documented and suppressed with its qualified rule ID.

.PARAMETER Context
    RuleBehavior.SearchNestedScriptBlocks controls traversal. The default is
    scope-local.

.EXAMPLE
    Test-EmptyCatchBlock -ScriptBlockAst {
        try { Get-Item 'optional' -ErrorAction Stop }
        catch {}
    }.Ast
#>
function Test-EmptyCatchBlock {
    [CmdletBinding(DefaultParameterSetName='ScriptBlockAst')]
    [OutputType('NitpickFinding', 'PSCustomObject')]
    param(
        [Parameter(Mandatory,ParameterSetName='ScriptBlockAst')]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst] $ScriptBlockAst,

        [Parameter(ParameterSetName='ScriptBlockAst')]
        [IDictionary] $Context,

        [Parameter(Mandatory,ParameterSetName='Details')]
        [switch] $Details
    )

    $Command = $PSCmdlet.MyInvocation.MyCommand
    $RuleName = $Command.Noun
    $RuleId = "Nitpick/$RuleName"
    $Metadata = [pscustomobject]@{
        Name = $RuleName
        CommandName = $Command.Name
        Category = 'Quality'
        Description = 'Detects catch blocks that contain no statements.'
        Severity = 'Warning'
        Explanation = 'An empty catch block silently discards an error and can hide operational failures. Recover, log, rethrow, or explicitly suppress the finding when the error is intentionally ignored.'
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Behavior = $Context.RuleBehavior
    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $EmptyCatches = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [CatchClauseAst] -and
            $Node.Body.Statements.Count -eq 0
    }, $ShouldRecurse)

    foreach ($Catch in $EmptyCatches) {
        $FilePath = if ($Catch.Extent.File) {
            $Catch.Extent.File
        } else {
            '<ScriptBlock>'
        }

        New-NitpickFinding `
            -RuleId $RuleId `
            -Message 'This catch block is empty and silently discards the error. Recover, log, rethrow, or explicitly suppress the finding when ignoring the error is intentional.' `
            -ViolationExtent $Catch.Body.Extent `
            -Severity $Metadata.Severity `
            -ScriptPath $FilePath `
            -Explanation $Metadata.Explanation
    }
}
