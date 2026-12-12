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

    $GetTypeFromExpression = $null
    $GetVariableType = $null
    # Peel parser wrappers so type inference sees the expression that produces the value.
    $UnwrapExpression = {
        param([Ast] $Expression)

        while ($true) {
            if ($Expression -is [ParenExpressionAst]) {
                $Expression = $Expression.Pipeline
                continue
            }

            if ($Expression -is [CommandExpressionAst] -and
                $Expression.Redirections.Count -eq 0
            ) {
                $Expression = $Expression.Expression
                continue
            }

            if ($Expression -is [PipelineAst] -and
                $Expression.PipelineElements.Count -eq 1 -and
                -not ($Expression.PSObject.Properties['Background'] -and
                    $Expression.Background)
            ) {
                $Expression = $Expression.PipelineElements[0]
                continue
            }

            return $Expression
        }
    }

    $GetTypeFromExpression = {
        param([Ast] $Expression)

        $Expression = & $UnwrapExpression $Expression

        if ($Expression -is [ConvertExpressionAst]) {
            return $Expression.Type.TypeName.GetReflectionType()
        }

        if ($Expression -is [InvokeMemberExpressionAst] -and
            $Expression.Member -is [StringConstantExpressionAst]
        ) {
            if ($Expression.Static -and
                $Expression.Member.Value -ieq 'new' -and
                $Expression.Expression -is [TypeExpressionAst]
            ) {
                return $Expression.Expression.TypeName.GetReflectionType()
            }

            if (-not $Expression.Static) {
                # Fluent method calls (eg `$Foo.Add('Bar').Add('Baz')`) return a new expression
                # whose receiver is the previous call.
                $Receiver = $Expression.Expression
                $ReceiverType = if ($Receiver -is [VariableExpressionAst] -and
                    $GetVariableType
                ) {
                    $Scope = $Receiver.Parent
                    while ($Scope -and $Scope -isnot [ScriptBlockAst]) {
                        $Scope = $Scope.Parent
                    }

                    if ($Scope) {
                        & $GetVariableType $Receiver $Scope
                    }
                } else {
                    & $GetTypeFromExpression $Receiver
                }
                if (-not $ReceiverType) { return $null }

                $ReturnTypes = @(
                    $ReceiverType.GetMethods() |
                        Where-Object {
                            $_.Name -ieq $Expression.Member.Value -and
                                -not $_.IsStatic
                        } |
                        Select-Object -ExpandProperty ReturnType -Unique
                )
                if ($ReturnTypes.Count -eq 1 -and $ReturnTypes[0] -ne [void]) {
                    return $ReturnTypes[0]
                }
            }
        }

        return $null
    }

    $GetVariableType = {
        param(
            [VariableExpressionAst] $Variable,
            [ScriptBlockAst] $Scope
        )

        $Name = $Variable.VariablePath.UserPath
        $Types = [System.Collections.Generic.List[System.Type]]::new()

        if ($Scope.ParamBlock) {
            foreach ($Parameter in $Scope.ParamBlock.Parameters) {
                if ($Parameter.Name.VariablePath.UserPath -ine $Name) { continue }
                $Type = $Parameter.StaticType
                if ($Type -and $Type -ne [object]) {
                    $Types.Add($Type)
                }
            }
        }

        # Require every same-scope assignment to support one unambiguous type.
        $Assignments = $Scope.FindAll({
            param($Node)

            if ($Node -isnot [AssignmentStatementAst]) { return $false }

            $Left = $Node.Left
            while ($Left -is [ConvertExpressionAst]) {
                $Left = $Left.Child
            }

            $Left -is [VariableExpressionAst] -and
                $Left.VariablePath.UserPath -ieq $Name
        }, $false)

        foreach ($Assignment in $Assignments) {
            $Type = & $GetTypeFromExpression $Assignment.Right
            if (-not $Type) { return $null }
            $Types.Add($Type)
        }

        if ($Types.Count -eq 0) { return $null }
        $DistinctTypes = @($Types | Select-Object -Unique)
        if ($DistinctTypes.Count -ne 1) { return $null }
        return $DistinctTypes[0]
    }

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

        $Receiver = $Invocation.Expression
        $ReceiverType = & $GetTypeFromExpression $Receiver
        if (-not $ReceiverType -and $Receiver -is [VariableExpressionAst]) {
            $Scope = $Receiver.Parent
            while ($Scope -and $Scope -isnot [ScriptBlockAst]) {
                $Scope = $Scope.Parent
            }
            if (-not $Scope) { continue }
            $ReceiverType = & $GetVariableType $Receiver $Scope
        }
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
