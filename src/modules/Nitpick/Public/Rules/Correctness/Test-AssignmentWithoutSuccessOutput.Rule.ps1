using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects assignments whose direct input produces no success output.

.DESCRIPTION
    Reports direct assignments from a void cast, a success-stream file
    redirection, or the built-in Out-Null command. These operations can be
    intentional, so the rule does not offer an automatic correction.

.PARAMETER ScriptBlockAst
    The parsed target to inspect.

.PARAMETER Context
    Optional invocation data. RuleBehavior.SearchNestedScriptBlocks controls traversal.

.PARAMETER Details
    Returns rule metadata instead of findings.

.EXAMPLE
    Test-AssignmentWithoutSuccessOutput -ScriptBlockAst {
        $Result = Get-Process | Out-Null
    }.Ast

    Reports that the assignment cannot capture the suppressed output.
#>
function Test-AssignmentWithoutSuccessOutput {
    [CmdletBinding(DefaultParameterSetName = 'ScriptBlockAst')]
    [OutputType('NitpickFinding', 'PSCustomObject')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'ScriptBlockAst')]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst] $ScriptBlockAst,

        [Parameter(ParameterSetName = 'ScriptBlockAst')]
        [IDictionary] $Context,

        [Parameter(Mandatory, ParameterSetName = 'Details')]
        [switch] $Details
    )

    $Command = $PSCmdlet.MyInvocation.MyCommand
    $RuleName = $Command.Noun
    $RuleId = "Nitpick/$RuleName"
    $Metadata = [pscustomobject]@{
        Name = $RuleName
        CommandName = $Command.Name
        Category = 'Correctness'
        Description = 'Detects assignments whose direct input produces no success output.'
        Severity = 'Warning'
        Explanation = 'The assignment cannot capture output that is discarded or redirected elsewhere. Verify whether the assignment or output handling is intended.'
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Behavior = $Context.RuleBehavior
    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $Assignments = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [AssignmentStatementAst] -and
            $Node.Operator -eq [TokenKind]::Equals
    }, $ShouldRecurse)

    $OutNullCommand = Get-Command -Name Out-Null -ErrorAction SilentlyContinue
    $OutNullShadowed = $null -eq $OutNullCommand -or
        $OutNullCommand.CommandType -ne 'Cmdlet' -or
        $OutNullCommand.Source -ne 'Microsoft.PowerShell.Core'

    $ShadowingDefinitions = $ScriptBlockAst.FindAll({
        param($Node)

        if ($Node -is [FunctionDefinitionAst]) {
            return $Node.Name -match '^(?:(?:global|local|script|private):)?Out-Null$'
        }

        if ($Node -is [CommandAst] -and
            $Node.GetCommandName() -in 'Set-Alias', 'New-Alias', 'Set-Item', 'New-Item'
        ) {
            $Elements = $Node.FindAll({
                param($Element)

                $Element -is [StringConstantExpressionAst]
            }, $false)

            foreach ($Element in $Elements) {
                if ($Element -is [StringConstantExpressionAst] -and
                    $Element.Value -match '^(?:alias:)?Out-Null$'
                ) {
                    return $true
                }
            }
        }

        return $false
    }, $true)

    if ($ShadowingDefinitions.Count -gt 0) { $OutNullShadowed = $true }

    foreach ($Assignment in $Assignments) {
        if ($Assignment.Left -is [VariableExpressionAst] -and
            $Assignment.Left.VariablePath.UserPath -eq 'null'
        ) {
            continue
        }

        $Current = $Assignment.Right
        $Violation = $null

        while ($null -ne $Current) {
            if ($Current -is [PipelineAst]) {
                if ($Current.PSObject.Properties['Background'] -and $Current.Background) {
                    break
                }

                $Current = $Current.PipelineElements[-1]
                continue
            }

            if ($Current -is [CommandBaseAst]) {
                $MergesIntoOutput = $false
                $OutputRedirection = $null

                foreach ($Redirection in $Current.Redirections) {
                    if ($Redirection -is [MergingRedirectionAst] -and
                        $Redirection.ToStream -eq 'Output'
                    ) {
                        $MergesIntoOutput = $true
                    } elseif ($Redirection -is [FileRedirectionAst] -and
                        $Redirection.FromStream -in 'Output', 'All'
                    ) {
                        $OutputRedirection = $Redirection
                    }
                }

                if ($MergesIntoOutput) { break }

                if ($null -ne $OutputRedirection) {
                    $Violation = $OutputRedirection
                    break
                }
            }

            if ($Current -is [CommandAst]) {
                $Name = $Current.GetCommandName()

                if ($Current.InvocationOperator -eq [TokenKind]::Unknown -and
                    ($Name -ieq 'Microsoft.PowerShell.Core\Out-Null' -or
                        ($Name -ieq 'Out-Null' -and -not $OutNullShadowed))
                ) {
                    $Violation = $Current
                }

                break
            }

            if ($Current -is [CommandExpressionAst]) {
                $Current = $Current.Expression
                continue
            }

            if ($Current -is [ParenExpressionAst]) {
                $Current = $Current.Pipeline
                continue
            }

            if ($Current -is [ConvertExpressionAst] -and
                $Current.Type.TypeName.FullName -ieq 'void'
            ) {
                $Violation = $Current.Type
            }

            break
        }

        if ($null -eq $Violation) { continue }

        $FilePath = if ($Violation.Extent.File) {
            $Violation.Extent.File
        } else {
            '<ScriptBlock>'
        }

        New-NitpickFinding `
            -RuleId $RuleId `
            -Message 'This assignment receives no success output; verify whether the assignment or output handling is intended.' `
            -ViolationExtent $Violation.Extent `
            -Severity $Metadata.Severity `
            -ScriptPath $FilePath `
            -Explanation $Metadata.Explanation
    }
}
