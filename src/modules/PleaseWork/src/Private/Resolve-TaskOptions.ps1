using namespace System.Collections.Generic
using namespace System.Management.Automation.Language
using namespace System.Threading

<#
.SYNOPSIS
    Resolves execution options from a task body.

.PARAMETER Name
    The task name used in validation errors.

.PARAMETER ScriptBlockAst
    The task body's abstract syntax tree.

.EXAMPLE
    Resolve-TaskOptions -Name test -ScriptBlockAst $TaskBodyAst

    Returns the task options and script text with the TaskOptions attribute removed.

.NOTES
    Examples run in the PleaseWork module's scope.
#>
function Resolve-TaskOptions {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [ScriptBlockAst] $ScriptBlockAst
    )

    foreach ($ParameterAst in @($ScriptBlockAst.ParamBlock.Parameters)) {
        $ParameterOptionAsts = @(
            foreach ($AttributeAst in $ParameterAst.Attributes) {
                $TypeName = $AttributeAst.TypeName.FullName
                if ($TypeName -ieq 'TaskOptions' -or
                    $TypeName -ieq 'TaskOptionsAttribute'
                ) {
                    $AttributeAst
                }
            }
        )

        if ($ParameterOptionAsts.Count -gt 0) {
            throw "TaskOptions for task '$Name' must decorate the task body, not a task parameter."
        }
    }

    $OptionAsts = @(
        foreach ($AttributeAst in $ScriptBlockAst.ParamBlock.Attributes) {
            $TypeName = $AttributeAst.TypeName.FullName

            if ($TypeName -ieq 'TaskOptions' -or
                $TypeName -ieq 'TaskOptionsAttribute'
            ) {
                $AttributeAst
            }
        }
    )

    if ($OptionAsts.Count -gt 1) {
        throw "Task '$Name' may declare only one TaskOptions attribute."
    }

    $Options = @{}
    $ScriptBlockText = $ScriptBlockAst.Extent.Text

    if ($ScriptBlockText.Length -lt 2 -or
        $ScriptBlockText[0] -ne '{' -or
        $ScriptBlockText[-1] -ne '}'
    ) {
        throw "Task '$Name' has an invalid scriptblock body."
    }

    $ScriptBlockText = $ScriptBlockText.Substring(1, $ScriptBlockText.Length - 2)

    if ($OptionAsts.Count -eq 1) {
        $OptionAst = $OptionAsts[0]

        if ($OptionAst.PositionalArguments.Count -gt 0) {
            throw "TaskOptions for task '$Name' does not accept positional arguments."
        }

        $Attribute = [TaskOptionsAttribute]::new()
        $SeenProperties = [HashSet[string]]::new(
            [StringComparer]::OrdinalIgnoreCase
        )

        foreach ($NamedArgument in $OptionAst.NamedArguments) {
            $PropertyName = $NamedArgument.ArgumentName

            if (-not $SeenProperties.Add($PropertyName)) {
                throw "TaskOptions for task '$Name' specifies '$PropertyName' more than once."
            }

            if ($PropertyName -ine 'ApartmentState') {
                throw "TaskOptions for task '$Name' has unknown option '$PropertyName'."
            }

            $ApartmentStateValue = $NamedArgument.Argument.SafeGetValue()
            if ($ApartmentStateValue -isnot [string]) {
                throw "TaskOptions ApartmentState for task '$Name' must be 'STA' or 'MTA'."
            }

            $ApartmentState = [ApartmentState]::Unknown

            try {
                $ApartmentState = [Enum]::Parse(
                    [ApartmentState],
                    $ApartmentStateValue,
                    $true
                )
            } catch {
                throw "TaskOptions ApartmentState for task '$Name' must be 'STA' or 'MTA'."
            }

            if ($ApartmentState -notin @(
                    [ApartmentState]::STA,
                    [ApartmentState]::MTA
                )
            ) {
                throw "TaskOptions ApartmentState for task '$Name' must be 'STA' or 'MTA'."
            }

            $Attribute.ApartmentState = $ApartmentState
            $Options.ApartmentState = $Attribute.ApartmentState.ToString()
        }

        $AttributeStart = $OptionAst.Extent.StartOffset -
            $ScriptBlockAst.Extent.StartOffset - 1

        $AttributeEnd = $OptionAst.Extent.EndOffset -
            $ScriptBlockAst.Extent.StartOffset - 1

        $ScriptBlockText = $ScriptBlockText.Remove(
            $AttributeStart,
            $AttributeEnd - $AttributeStart
        )
    }

    Write-Output ([pscustomobject] @{
        Options = $Options
        ScriptBlockText = $ScriptBlockText
    }) -NoEnumerate
}
