using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects pipeline-bound parameters without a process block.

.DESCRIPTION
    Reports parameters that accept pipeline input when their script or function
    has no process block. Without one, the body does not run once per input
    object. Explicitly disabled or indeterminate pipeline attributes are not
    reported. Filters with an implicit process block are recognized.

    Findings are diagnostic-only because moving statements into a process block
    can change their intended execution frequency.

.PARAMETER ScriptBlockAst
    The scriptblock to analyze.

.PARAMETER Context
    RuleBehavior.SearchNestedScriptBlocks controls traversal. The default is
    scope-local.

.PARAMETER Details
    Returns rule metadata instead of analyzing a scriptblock.

.EXAMPLE
    Test-MissingProcessBlock -ScriptBlockAst {
        param([Parameter(ValueFromPipeline)] $Item)
        Write-Output $Item
    }.Ast

    Reports the pipeline-bound parameter because the process block is missing.
#>
function Test-MissingProcessBlock {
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
        Description = 'Detects pipeline-bound parameters without a process block.'
        Severity = 'Warning'
        IncludePath = @('*.ps1', '*.psm1', '*.psd1')
        Explanation = 'Without a process block, the body does not execute once for each pipeline input object, ' +
            'and the bound parameter may only reflect the final input. Move per-object work into a process block, ' +
            'or suppress the finding if processing input another way is intentional.'
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Behavior = $Context.RuleBehavior

    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $Blocks = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [ScriptBlockAst]
    }, $ShouldRecurse)

    foreach ($Block in $Blocks) {
        if ($Block.ProcessBlock) { continue }

        $Parameters = @(
            if ($Block.ParamBlock) {
                $Block.ParamBlock.Parameters
            }

            if ($Block -ne $ScriptBlockAst -and $Block.Parent -is [FunctionDefinitionAst]) {
                $Block.Parent.Parameters
            }
        )

        foreach ($Parameter in $Parameters) {
            $AcceptsPipeline = $false

            foreach ($Attribute in $Parameter.Attributes) {
                if ($Attribute -isnot [AttributeAst] -or
                    $Attribute.TypeName.FullName -notin @(
                        'Parameter', 'ParameterAttribute',
                        'System.Management.Automation.Parameter',
                        'System.Management.Automation.ParameterAttribute'
                    )
                ) {
                    continue
                }

                foreach ($Argument in $Attribute.NamedArguments) {
                    if ($Argument.ArgumentName -notin 'ValueFromPipeline', 'ValueFromPipelineByPropertyName') {
                        continue
                    }

                    if ($Argument.ExpressionOmitted -or
                        ($Argument.Argument -is [VariableExpressionAst] -and
                            $Argument.Argument.VariablePath.UserPath -eq 'true') -or
                        ($Argument.Argument -is [ConstantExpressionAst] -and
                            $Argument.Argument.Value -is [ValueType] -and
                            [bool] $Argument.Argument.Value)
                    ) {
                        $AcceptsPipeline = $true
                        break
                    }
                }

                if ($AcceptsPipeline) { break }
            }

            if (-not $AcceptsPipeline) { continue }

            $FilePath = if ($Parameter.Extent.File) {
                $Parameter.Extent.File
            } else {
                '<ScriptBlock>'
            }

            $Message = "Pipeline-bound parameter '$($Parameter.Name.Extent.Text)' has no process block. " +
                'Move per-object work into a process block, or suppress this finding if another input-processing ' +
                'strategy is intentional.'

            New-NitpickFinding `
                -RuleId $RuleId `
                -Message $Message `
                -ViolationExtent $Parameter.Name.Extent `
                -Severity $Metadata.Severity `
                -ScriptPath $FilePath `
                -Explanation $Metadata.Explanation
        }
    }
}
