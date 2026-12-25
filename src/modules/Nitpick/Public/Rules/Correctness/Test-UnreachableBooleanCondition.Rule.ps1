using namespace System.Collections
using namespace System.Collections.Generic
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects contradictory conditions involving a derived Boolean variable.

.DESCRIPTION
    Checks Boolean variable, -not, -and, and -or expressions against an earlier
    assignment in the same statement block. Only the first if clause is checked.
    The check is intentionally bounded and skips expressions and intervening
    writes it cannot model. Indirect runtime changes to variables cannot be
    ruled out statically.

.PARAMETER ScriptBlockAst
    The script AST to analyze.

.PARAMETER Context
    RuleBehavior.SearchNestedScriptBlocks controls traversal.

.PARAMETER Details
    Returns rule metadata instead of analyzing a script.

.EXAMPLE
    Test-UnreachableBooleanCondition -ScriptBlockAst {
        $Derived = $Other -or -not $Valid
        if (-not $Valid -and -not $Derived) {}
    }.Ast

    Reports the contradictory if condition.
#>
function Test-UnreachableBooleanCondition {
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
        Description = 'Detects contradictory conditions involving a derived Boolean variable.'
        Severity = 'Warning'
        Explanation = 'A prior Boolean assignment makes this condition false for every combination of its inputs, ' +
            'provided those variables have not changed indirectly. Check the intended logic.'
    }

    if ($Details) { return $Metadata }

    $Behavior = $Context.RuleBehavior

    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    # Validate the supported expression subset while collecting its input names.
    $GetVariables = $null

    $GetVariables = {
        param([Ast] $Node, [HashSet[string]] $Names)

        $Node = Resolve-NitpickExpressionAst -InputObject $Node

        if ($Node -is [VariableExpressionAst]) {
            $Name = $Node.VariablePath.UserPath
            if ($Name -in @('true', 'false')) { return $true }

            if (-not $Node.VariablePath.IsUnqualified -or
                $Name -in @('?', '_', 'args', 'input', 'this')
            ) {
                return $false
            }

            $null = $Names.Add($Name)
            return $true
        }

        if ($Node -is [UnaryExpressionAst] -and $Node.TokenKind -in @('Not', 'Exclaim')) {
            return (& $GetVariables $Node.Child $Names)
        }

        if ($Node -is [BinaryExpressionAst] -and $Node.Operator -in @('And', 'Or')) {
            return ((& $GetVariables $Node.Left $Names) -and (& $GetVariables $Node.Right $Names))
        }

        return $false
    }

    # Evaluate only expressions already accepted by $GetVariables.
    $Evaluate = $null

    $Evaluate = {
        param([Ast] $Node, [hashtable] $Values)

        $Node = Resolve-NitpickExpressionAst -InputObject $Node

        if ($Node -is [VariableExpressionAst]) {
            $Name = $Node.VariablePath.UserPath
            if ($Name -eq 'true') { return $true }
            if ($Name -eq 'false') { return $false }
            return [bool] $Values[$Name]
        }

        if ($Node -is [UnaryExpressionAst]) {
            return -not (& $Evaluate $Node.Child $Values)
        }

        if ($Node.Operator -eq 'And') {
            return ((& $Evaluate $Node.Left $Values) -and (& $Evaluate $Node.Right $Values))
        }

        return ((& $Evaluate $Node.Left $Values) -or (& $Evaluate $Node.Right $Values))
    }

    $IfStatements = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [IfStatementAst]
    }, $ShouldRecurse)

    foreach ($IfStatement in $IfStatements) {
        # Restrict assignments to earlier siblings so they execute on the way here.
        $Parent = $IfStatement.Parent
        if ($Parent -isnot [StatementBlockAst] -and $Parent -isnot [NamedBlockAst]) { continue }
        $Statements = @($Parent.Statements)
        $IfIndex = [array]::IndexOf($Statements, $IfStatement)
        if ($IfIndex -le 0) { continue }

        foreach ($Clause in $IfStatement.Clauses) {
            # Earlier elseif clauses could have side effects we do not model.
            if ($Clause -ne $IfStatement.Clauses[0]) { break }
            $Condition = $Clause.Item1
            $ConditionNames = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            if (-not (& $GetVariables $Condition $ConditionNames)) { continue }

            # Look backward for an assignment to a variable used by the condition.
            for ($Index = $IfIndex - 1; $Index -ge 0; $Index--) {
                $Assignment = $Statements[$Index]

                if ($Assignment -isnot [AssignmentStatementAst] -or
                    $Assignment.Operator -ne 'Equals' -or
                    $Assignment.Left -isnot [VariableExpressionAst] -or
                    -not $Assignment.Left.VariablePath.IsUnqualified
                ) { continue }

                $DerivedName = $Assignment.Left.VariablePath.UserPath
                if (-not $ConditionNames.Contains($DerivedName)) { continue }
                $InputNames = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

                if (-not (& $GetVariables $Assignment.Right $InputNames) -or
                    $InputNames.Contains($DerivedName)
                ) { continue }

                $TrackedNames = [HashSet[string]]::new(
                    $ConditionNames, [StringComparer]::OrdinalIgnoreCase
                )

                $TrackedNames.UnionWith($InputNames)
                $HasUncertainWrite = $false

                # Discard the relationship if an intervening operation could change it.
                for ($Between = $Index + 1; $Between -lt $IfIndex; $Between++) {
                    $Risk = $Statements[$Between].Find({
                        param($Node)

                        if ($Node -is [AssignmentStatementAst]) {
                            return $null -ne $Node.Left.Find({
                                param($Left)

                                $Left -is [VariableExpressionAst] -and (
                                    -not $Left.VariablePath.IsUnqualified -or
                                    $TrackedNames.Contains($Left.VariablePath.UserPath)
                                )
                            }, $true)
                        }

                        if ($Node -is [ForEachStatementAst]) {
                            return -not $Node.Variable.VariablePath.IsUnqualified -or
                                $TrackedNames.Contains($Node.Variable.VariablePath.UserPath)
                        }

                        if ($Node -is [UnaryExpressionAst] -and
                            $Node.TokenKind.ToString() -match 'PlusPlus|MinusMinus'
                        ) {
                            return $null -ne $Node.Find({
                                param($Child)

                                $Child -is [VariableExpressionAst] -and (
                                    -not $Child.VariablePath.IsUnqualified -or
                                    $TrackedNames.Contains($Child.VariablePath.UserPath)
                                )
                            }, $true)
                        }

                        if ($Node -is [InvokeMemberExpressionAst]) {
                            return $true
                        }

                        if ($Node -is [ConvertExpressionAst] -and
                            $Node.Type.TypeName.FullName -eq 'ref'
                        ) {
                            return $true
                        }

                        if ($Node -is [CommandAst]) {
                            $Name = $Node.GetCommandName()

                            return $Node.InvocationOperator -eq 'Dot' -or
                                -not $Name -or
                                $Name -match '(^|\\)(Set|New|Clear|Remove)-Variable$|(^|\\)Invoke-Expression$' -or
                                $Name -in @('sv', 'nv', 'clv', 'rv', 'iex')
                        }

                        return $false
                    }, $true)

                    if ($Risk) {
                        $HasUncertainWrite = $true
                        break
                    }
                }

                if ($HasUncertainWrite) { continue }

                $null = $TrackedNames.Remove($DerivedName)
                if ($TrackedNames.Count -gt 6) { continue }
                $Names = @($TrackedNames)
                $CanBeTrue = $false

                # Try every input truth combination, capped at 64; substitute the
                # assigned value before checking whether the condition can be true.
                for ($Mask = 0; $Mask -lt (1 -shl $Names.Count); $Mask++) {
                    $Values = @{}

                    for ($Bit = 0; $Bit -lt $Names.Count; $Bit++) {
                        $Values[$Names[$Bit]] = [bool] ($Mask -band (1 -shl $Bit))
                    }

                    $Values[$DerivedName] = & $Evaluate $Assignment.Right $Values

                    if (& $Evaluate $Condition $Values) {
                        $CanBeTrue = $true
                        break
                    }
                }

                if ($CanBeTrue) { continue }

                $FilePath =
                    if ($Condition.Extent.File) { $Condition.Extent.File }
                    else { '<ScriptBlock>' }

                New-NitpickFinding `
                    -RuleId $RuleId `
                    -Message ('This condition cannot be true given the earlier Boolean assignment, ' +
                        'unless its variables change indirectly. Check the intended logic.') `
                    -ViolationExtent $Condition.Extent `
                    -Severity $Metadata.Severity `
                    -ScriptPath $FilePath `
                    -Explanation $Metadata.Explanation

                break
            }
        }
    }
}
