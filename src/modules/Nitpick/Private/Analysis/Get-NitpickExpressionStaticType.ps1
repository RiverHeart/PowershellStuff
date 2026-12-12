using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Infers a conservative static type for a supported expression.

.DESCRIPTION
    Supports casts, static new calls, same-scope variables, and instance method
    calls with one statically distinct non-void return type. Unknown or ambiguous
    expressions are not inferred.

.PARAMETER InputObject
    Expression node to inspect.

.PARAMETER Scope
    Scriptblock used for same-scope variable inference.

.EXAMPLE
    $Ast = { [System.Text.StringBuilder]::new().Append('value') }.Ast

    Get-NitpickExpressionStaticType `
        -InputObject $Ast.EndBlock.Statements[0] `
        -Scope $Ast

    Returns System.Text.StringBuilder.

.NOTES
    This is a private Nitpick helper; examples run in module scope.
#>
function Get-NitpickExpressionStaticType {
    [CmdletBinding()]
    [OutputType([type])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [Ast] $InputObject,

        [ScriptBlockAst] $Scope
    )

    $Expression = Resolve-NitpickExpressionAst -InputObject $InputObject
    if (-not $Expression) { return $null }

    if ($Expression -is [VariableExpressionAst]) {
        if (-not $Scope) {
            $CandidateScope = $Expression.Parent
            while ($CandidateScope -and $CandidateScope -isnot [ScriptBlockAst]) {
                $CandidateScope = $CandidateScope.Parent
            }
            if ($CandidateScope) {
                $Scope = $CandidateScope
            }
        }

        if ($Scope) {
            $Type = Get-NitpickVariableStaticType `
                -Variable $Expression `
                -Scope $Scope
            if ($Type) { Write-Output $Type }
        }
        return
    }

    if ($Expression -is [ConvertExpressionAst]) {
        $Type = $Expression.Type.TypeName.GetReflectionType()
        if ($Type) { Write-Output $Type }
        return
    }

    if ($Expression -isnot [InvokeMemberExpressionAst] -or
        $Expression.Member -isnot [StringConstantExpressionAst]
    ) {
        return
    }

    if ($Expression.Static -and
        $Expression.Member.Value -ieq 'new' -and
        $Expression.Expression -is [TypeExpressionAst]
    ) {
        $Type = $Expression.Expression.TypeName.GetReflectionType()
        if ($Type) { Write-Output $Type }
        return
    }

    if ($Expression.Static) { return }

    # The receiver can itself be a fluent call, so infer through the chain until
    # it reaches a cast, constructor, or variable with a known type.
    $ReceiverType = Get-NitpickExpressionStaticType `
        -InputObject $Expression.Expression `
        -Scope $Scope
    if (-not $ReceiverType) { return }

    $ReturnTypes = @(
        $ReceiverType.GetMethods() |
            Where-Object {
                $_.Name -ieq $Expression.Member.Value -and
                    -not $_.IsStatic
            } |
            Select-Object -ExpandProperty ReturnType -Unique
    )

    if ($ReturnTypes.Count -eq 1 -and $ReturnTypes[0] -ne [void]) {
        Write-Output $ReturnTypes[0]
    }
}
