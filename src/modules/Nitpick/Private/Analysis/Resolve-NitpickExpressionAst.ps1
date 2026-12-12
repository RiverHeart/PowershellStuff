using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Removes AST wrappers that do not change an expression's value.

.DESCRIPTION
    Unwraps parentheses, command expressions, and single-element pipelines when
    no redirection or background execution is present. Pipelines with additional
    elements or observable execution behavior remain intact.

.PARAMETER InputObject
    Expression node to unwrap.

.EXAMPLE
    $Ast = { ($Value) }.Ast
    Resolve-NitpickExpressionAst -InputObject $Ast.EndBlock.Statements[0]

    Returns the underlying VariableExpressionAst for $Value.

.NOTES
    This is a private Nitpick helper; examples run in module scope.
#>
function Resolve-NitpickExpressionAst {
    [CmdletBinding()]
    [OutputType([Ast])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [Ast] $InputObject
    )

    $Current = $InputObject
    while ($null -ne $Current) {
        if ($Current -is [ParenExpressionAst]) {
            $Current = $Current.Pipeline
            continue
        }

        if ($Current -is [CommandExpressionAst] -and
            $Current.Redirections.Count -eq 0
        ) {
            $Current = $Current.Expression
            continue
        }

        if ($Current -is [PipelineAst] -and
            $Current.PipelineElements.Count -eq 1 -and
            -not ($Current.PSObject.Properties['Background'] -and
                $Current.Background) -and
            $Current.PipelineElements[0] -is [CommandExpressionAst] -and
            $Current.PipelineElements[0].Redirections.Count -eq 0
        ) {
            $Current = $Current.PipelineElements[0].Expression
            continue
        }

        return $Current
    }

    return $null
}
