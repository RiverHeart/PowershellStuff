using namespace System.Collections.Generic
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Infers a conservative static type for a variable in one lexical scope.

.DESCRIPTION
    Combines explicit parameter types with statically inferable assignments in
    the supplied scriptblock. A variable is inferred only when every known
    assignment has a supported expression type and all known types agree.

.PARAMETER Variable
    Variable expression whose type should be inferred.

.PARAMETER Scope
    Scriptblock that owns the lexical variable scope.

.EXAMPLE
    $Ast = {
        $Items = [System.Text.StringBuilder]::new()
    }.Ast

    Get-NitpickVariableStaticType `
        -Variable $Ast.EndBlock.Statements[1].Pipeline.PipelineElements[0].Expression `
        -Scope $Ast

    Returns System.Text.StringBuilder.

.NOTES
    This is a private Nitpick helper; examples run in module scope.
#>
function Get-NitpickVariableStaticType {
    [CmdletBinding()]
    [OutputType([type])]
    param(
        [Parameter(Mandatory)]
        [VariableExpressionAst] $Variable,

        [Parameter(Mandatory)]
        [ScriptBlockAst] $Scope
    )

    $Name = $Variable.VariablePath.UserPath
    $Types = [List[type]]::new()

    if ($Scope.ParamBlock) {
        foreach ($Parameter in $Scope.ParamBlock.Parameters) {
            if ($Parameter.Name.VariablePath.UserPath -ine $Name) { continue }

            $Type = $Parameter.StaticType
            if ($Type -and $Type -ne [object]) {
                $Types.Add($Type)
            }
        }
    }

    $Assignments = $Scope.FindAll({
        param($Node)

        if ($Node -isnot [AssignmentStatementAst]) { return $false }

        $Left = Resolve-NitpickExpressionAst -InputObject $Node.Left
        $Left -is [VariableExpressionAst] -and
            $Left.VariablePath.UserPath -ieq $Name
    }, $false)

    foreach ($Assignment in $Assignments) {
        $Type = Get-NitpickExpressionStaticType `
            -InputObject $Assignment.Right `
            -Scope $Scope

        if (-not $Type) { return $null }
        $Types.Add($Type)
    }

    if ($Types.Count -eq 0) { return $null }

    $DistinctTypes = @($Types | Select-Object -Unique)
    if ($DistinctTypes.Count -ne 1) { return $null }

    Write-Output $DistinctTypes[0]
}
