using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects unconsumed return values from known collection mutations.

.DESCRIPTION
    Reports directly emitted, value-returning mutation calls when the receiver
    type can be established statically. The rule recognizes a bounded set of
    collection methods plus the fluent Append methods on StringBuilder and
    verifies that the resolved method is not void.

    Assignments, casts to [void], conditions, pipelines, and redirections are
    excluded because they consume or intentionally handle the value. Unknown
    receiver types and method-return values outside the mutator set are not
    reported. Findings are diagnostic-only because returning the status can be
    intentional.

.PARAMETER Context
    RuleBehavior.SearchNestedScriptBlocks controls traversal. The default is
    scope-local.

.EXAMPLE
    Test-SuccessStreamLeakage -ScriptBlockAst {
        param([System.Collections.ArrayList] $Items)
        $Items.Add('value')
    }.Ast
#>
function Test-SuccessStreamLeakage {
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
        Category = 'Correctness'
        Description = 'Detects emitted return values from known collection mutations.'
        Severity = 'Warning'
        Explanation = 'Collection mutations can return an index, status, or Boolean while their primary effect is changing the collection. If that value is incidental, an unassigned call leaks it into the success stream. Discard it explicitly with $null assignment or a [void] cast, or suppress the finding when the status is intentional.'
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Behavior = $Context.RuleBehavior
    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $MutatorNames = @(
        'Add'
        'AddRange'
        'Insert'
        'InsertRange'
        'Remove'
        'RemoveAll'
        'RemoveAt'
        'RemoveRange'
        'Set'
        'TryAdd'
        'TryRemove'
        'TryUpdate'
    )
    $StringBuilderMutatorNames = @(
        'Append'
        'AppendFormat'
        'AppendLine'
    )

    $Invocations = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [InvokeMemberExpressionAst] -and
            -not $Node.Static -and
            $Node.Member -is [StringConstantExpressionAst] -and
            (
                $Node.Member.Value -in $MutatorNames -or
                    $Node.Member.Value -in $StringBuilderMutatorNames
            )
    }, $ShouldRecurse)

    foreach ($Invocation in $Invocations) {
        $Pipeline = $Invocation.Parent
        if ($Pipeline -isnot [CommandExpressionAst] -or
            $Pipeline.Redirections.Count -gt 0
        ) { continue }

        $Statement = $Pipeline.Parent
        if ($Statement -isnot [PipelineAst] -or
            $Statement.PipelineElements.Count -ne 1 -or
            ($Statement.PSObject.Properties['Background'] -and $Statement.Background) -or
            (
                $Statement.Parent -isnot [StatementBlockAst] -and
                $Statement.Parent -isnot [NamedBlockAst]
            )
        ) { continue }

        $ReceiverType = Get-NitpickExpressionStaticType -InputObject $Invocation.Expression
        if (-not $ReceiverType) { continue }

        $MethodName = $Invocation.Member.Value
        # Append-like names are only mutators when the receiver is StringBuilder.
        $IsKnownMutator = $MethodName -in $MutatorNames -or
            (
                $ReceiverType -eq [System.Text.StringBuilder] -and
                    $MethodName -in $StringBuilderMutatorNames
            )
        if (-not $IsKnownMutator) { continue }

        $Methods = @($ReceiverType.GetMethods() | Where-Object {
            $_.Name -ieq $MethodName -and
                -not $_.IsStatic -and
                $_.ReturnType -ne [void]
        })
        if ($Methods.Count -eq 0) { continue }

        $FilePath = if ($Invocation.Extent.File) {
            $Invocation.Extent.File
        } else {
            '<ScriptBlock>'
        }

        New-NitpickFinding `
            -RuleId $RuleId `
            -Message "The '$MethodName' call returns a value that is emitted into the success stream. Assign that value when needed, or discard it explicitly with `$null assignment or a [void] cast." `
            -ViolationExtent $Invocation.Extent `
            -Severity $Metadata.Severity `
            -ScriptPath $FilePath `
            -Explanation $Metadata.Explanation
    }
}
