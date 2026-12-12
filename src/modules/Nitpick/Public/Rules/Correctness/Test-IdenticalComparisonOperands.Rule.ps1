using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects comparison operators whose operands have the same expression.

.DESCRIPTION
    Reports comparison expressions with structurally identical operands.
    Repeated command calls, method invocations, and other executable
    subexpressions are excluded because separate evaluations can produce
    different values.

    Findings are diagnostic-only. A comparison against the same expression is
    usually a copy-and-paste defect, but the rule cannot prove the author's
    intent.

.PARAMETER Context
    RuleBehavior.SearchNestedScriptBlocks controls traversal. The default is
    scope-local.

.EXAMPLE
    Test-IdenticalComparisonOperands -ScriptBlockAst {
        if ($Expected -eq $Expected) {}
    }.Ast
#>
function Test-IdenticalComparisonOperands {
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
        Description = 'Detects comparison operators with identical operands.'
        Severity = 'Warning'
        Explanation = 'Comparing an expression with itself is usually a copy-and-paste defect. Verify whether one operand was intended to reference a different value.'
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Behavior = $Context.RuleBehavior
    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $Unwrap = {
        param([Ast] $Node)

        while ($true) {
            if ($Node -is [ParenExpressionAst]) {
                $Node = $Node.Pipeline
                continue
            }

            if ($Node -is [PipelineAst] -and
                $Node.PipelineElements.Count -eq 1 -and
                -not ($Node.PSObject.Properties['Background'] -and $Node.Background)
            ) {
                $Element = $Node.PipelineElements[0]
                if ($Element -is [CommandExpressionAst] -and
                    $Element.Redirections.Count -eq 0
                ) {
                    $Node = $Element.Expression
                    continue
                }
            }

            return $Node
        }
    }

    $GetIdentity = $null
    $GetIdentity = {
        param([Ast] $Node)

        $Node = & $Unwrap $Node

        if ($Node -is [VariableExpressionAst]) {
            return "variable:$($Node.VariablePath.UserPath.ToLowerInvariant())"
        }

        if ($Node -is [StringConstantExpressionAst]) {
            $Length = $Node.Value.Length
            return "string:$Length`:$($Node.Value)"
        }

        if ($Node -is [ConstantExpressionAst]) {
            if ($null -eq $Node.Value) {
                return 'constant:null'
            }

            $TypeName = $Node.Value.GetType().FullName
            $Value = [System.Convert]::ToString(
                $Node.Value,
                [System.Globalization.CultureInfo]::InvariantCulture
            )
            return "constant:$TypeName`:$($Value.Length)`:$Value"
        }

        if ($Node -is [TypeExpressionAst]) {
            return "type:$($Node.TypeName.FullName.ToLowerInvariant())"
        }

        if ($Node -is [MemberExpressionAst] -and
            $Node -isnot [InvokeMemberExpressionAst]
        ) {
            $ReceiverIdentity = & $GetIdentity $Node.Expression
            $MemberIdentity =
                if ($Node.Member -is [StringConstantExpressionAst]) {
                    $Name = $Node.Member.Value.ToLowerInvariant()
                    "string:$($Name.Length)`:$Name"
                } else {
                    & $GetIdentity $Node.Member
                }
            if (-not $ReceiverIdentity -or -not $MemberIdentity) {
                return $null
            }

            return "member:$($Node.Static)`:$ReceiverIdentity`:$MemberIdentity"
        }

        if ($Node -is [IndexExpressionAst]) {
            $TargetIdentity = & $GetIdentity $Node.Target
            if (-not $TargetIdentity) { return $null }

            $IndexIdentities = @(
                foreach ($Index in $Node.Index) {
                    $Identity = & $GetIdentity $Index
                    if (-not $Identity) { return $null }
                    Write-Output $Identity
                }
            )
            return "index:$TargetIdentity`:$($IndexIdentities -join ':')"
        }

        if ($Node -is [ConvertExpressionAst]) {
            $ChildIdentity = & $GetIdentity $Node.Child
            if (-not $ChildIdentity) { return $null }
            return "convert:$($Node.Type.TypeName.FullName)`:$ChildIdentity"
        }

        if ($Node -is [UnaryExpressionAst]) {
            $TokenKind = $Node.TokenKind.ToString()
            if ($TokenKind -like '*PlusPlus' -or $TokenKind -like '*MinusMinus') {
                return $null
            }

            $ChildIdentity = & $GetIdentity $Node.Child
            if (-not $ChildIdentity) { return $null }
            return "unary:$TokenKind`:$ChildIdentity"
        }

        if ($Node -is [BinaryExpressionAst]) {
            $LeftIdentity = & $GetIdentity $Node.Left
            $RightIdentity = & $GetIdentity $Node.Right
            if (-not $LeftIdentity -or -not $RightIdentity) {
                return $null
            }
            return "binary:$($Node.Operator)`:$LeftIdentity`:$RightIdentity"
        }

        return $null
    }

    $ComparisonOperators = @(
        'Ieq'
        'Ceq'
        'Ine'
        'Cne'
        'Igt'
        'Cgt'
        'Ilt'
        'Clt'
        'Ige'
        'Cge'
        'Ile'
        'Cle'
        'Ilike'
        'Clike'
        'Inotlike'
        'Cnotlike'
        'Imatch'
        'Cmatch'
        'Inotmatch'
        'Cnotmatch'
        'Icontains'
        'Ccontains'
        'Inotcontains'
        'Cnotcontains'
        'Iin'
        'Cin'
        'Inotin'
        'Cnotin'
        'Is'
        'IsNot'
    )

    $Comparisons = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [BinaryExpressionAst] -and
            $Node.Operator.ToString() -in $ComparisonOperators
    }, $ShouldRecurse)

    foreach ($Comparison in $Comparisons) {
        $LeftIdentity = & $GetIdentity $Comparison.Left
        $RightIdentity = & $GetIdentity $Comparison.Right
        if (-not $LeftIdentity -or $LeftIdentity -cne $RightIdentity) {
            continue
        }

        $FilePath = if ($Comparison.Extent.File) {
            $Comparison.Extent.File
        } else {
            '<ScriptBlock>'
        }

        New-NitpickFinding `
            -RuleId $RuleId `
            -Message 'Both comparison operands are the same expression; verify that one operand was not repeated by mistake.' `
            -ViolationExtent $Comparison.Extent `
            -Severity $Metadata.Severity `
            -ScriptPath $FilePath `
            -Explanation $Metadata.Explanation
    }
}
