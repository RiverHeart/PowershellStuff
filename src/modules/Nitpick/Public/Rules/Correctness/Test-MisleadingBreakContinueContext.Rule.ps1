using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects break and continue statements that escape a ForEach-Object callback.

.DESCRIPTION
    Reports break and continue statements in ForEach-Object scriptblocks when no
    language loop or switch in that callback consumes them. These keywords do
    not control ForEach-Object iteration; they can instead affect an enclosing
    control structure or terminate the surrounding script execution.

    Controls consumed by a loop or switch in the callback are excluded. Break
    and continue inside -Parallel and nested deferred scriptblocks are not
    analyzed because their execution context differs.

.PARAMETER Context
    RuleBehavior.SearchNestedScriptBlocks controls traversal. The default is
    scope-local.

.EXAMPLE
    Test-MisleadingBreakContinueContext -ScriptBlockAst {
        $Items | ForEach-Object {
            if (-not $_) { continue }
        }
    }.Ast
#>
function Test-MisleadingBreakContinueContext {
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
        Description = 'Detects break and continue statements that escape a ForEach-Object callback.'
        Severity = 'Warning'
        Explanation = 'ForEach-Object is a command, not a language loop. Without a callback-local loop or switch, break and continue can affect an enclosing control structure or terminate surrounding script execution. Use return to stop the current callback, or restructure the iteration explicitly.'
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Behavior = $Context.RuleBehavior
    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $IsControlContainer = {
        param([Ast] $Node)

        $Node -is [ForStatementAst] -or
            $Node -is [ForEachStatementAst] -or
            $Node -is [WhileStatementAst] -or
            $Node -is [DoWhileStatementAst] -or
            $Node -is [DoUntilStatementAst] -or
            $Node -is [SwitchStatementAst]
    }

    $Commands = $ScriptBlockAst.FindAll({
        param($Node)

        if ($Node -isnot [CommandAst]) { return $false }

        $CommandName = $Node.GetCommandName()
        if (-not $CommandName) { return $false }
        $CommandName = ($CommandName -split '\\')[-1]

        $CommandName -in 'ForEach-Object', 'foreach', '%'
    }, $ShouldRecurse)

    foreach ($CommandAst in $Commands) {
        $PendingParameter = $null
        $CallbackBlocks = @(
            foreach ($Element in $CommandAst.CommandElements) {
                if ($Element -is [CommandParameterAst]) {
                    $PendingParameter = $Element.ParameterName
                    continue
                }

                if ($Element -is [ScriptBlockExpressionAst]) {
                    if (-not $PendingParameter -or
                        $PendingParameter -in 'Begin', 'Process', 'End'
                    ) {
                        Write-Output $Element.ScriptBlock
                    }

                    $PendingParameter = $null
                    continue
                }

                if ($Element -isnot [StringConstantExpressionAst] -or
                    $Element.Value -ne $CommandAst.GetCommandName()
                ) {
                    $PendingParameter = $null
                }
            }
        )

        foreach ($Callback in $CallbackBlocks) {
            $Controls = $Callback.FindAll({
                param($Node)

                $Node -is [BreakStatementAst] -or
                    $Node -is [ContinueStatementAst]
            }, $false)

            foreach ($Control in $Controls) {
                $IsConsumed = $false
                $Parent = $Control.Parent
                while ($Parent -and $Parent -ne $Callback) {
                    if (& $IsControlContainer $Parent) {
                        if (-not $Control.Label -or $Parent.Label -eq $Control.Label) {
                            $IsConsumed = $true
                            break
                        }
                    }

                    $Parent = $Parent.Parent
                }

                if ($IsConsumed) { continue }

                $Keyword = if ($Control -is [BreakStatementAst]) {
                    'break'
                } else {
                    'continue'
                }
                $FilePath = if ($Control.Extent.File) {
                    $Control.Extent.File
                } else {
                    '<ScriptBlock>'
                }

                New-NitpickFinding `
                    -RuleId $RuleId `
                    -Message "'$Keyword' does not control ForEach-Object iteration and is not consumed by a loop or switch inside this callback. Use 'return' for the current item or restructure the iteration to avoid affecting enclosing control flow." `
                    -ViolationExtent $Control.Extent `
                    -Severity $Metadata.Severity `
                    -ScriptPath $FilePath `
                    -Explanation $Metadata.Explanation
            }
        }
    }
}
