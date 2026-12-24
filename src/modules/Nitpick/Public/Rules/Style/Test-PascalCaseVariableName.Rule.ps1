using namespace System.Collections
using namespace System.Collections.Generic
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects variable names that are not in PascalCase.

.DESCRIPTION
    Capitalizes the first character and the character after each hyphen or
    underscore. Those delimiters are removed. Single-character and automatic
    variables are excluded. Any fix involving non-alphanumeric characters
    requires review; removing a delimiter can change variable identity.

.PARAMETER Context
    Optional invocation data. RuleBehavior.SearchNestedScriptBlocks controls
    traversal. Without this setting, traversal is scope-local.

.EXAMPLE
    Test-PascalCaseVariableName -ScriptBlockAst {
        $myValue = 1
        Write-Output $myValue
    }.Ast

    Reports the variable and suggests changing both occurrences to `$MyValue`.
#>
function Test-PascalCaseVariableName {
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
    $RuleName = if ($Command.Noun) { $Command.Noun } else { $Command.Name }
    $RuleId = "Nitpick/$RuleName"

    $Metadata = [pscustomobject]@{
        Name = $RuleName
        CommandName = $Command.Name
        Category = 'Style'
        Description = 'Detects variable names that are not in PascalCase.'
        Severity = 'Information'
        Enabled = $false
        Explanation = 'PascalCase makes variable word boundaries easier to scan consistently.'
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Behavior = $Context.RuleBehavior

    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $AutomaticVariableNames = @{}

    foreach ($Name in @(
        'args', 'confirmPreference', 'debugPreference', 'error', 'errorActionPreference',
        'event', 'eventArgs', 'eventSubscriber', 'executionContext', 'false', 'foreach',
        'home', 'host', 'input', 'lastexitcode', 'matches', 'myinvocation',
        'nestedpromptlevel', 'null', 'pid', 'profile', 'psboundparameters', 'pscmdlet',
        'pscommandpath', 'psculture', 'psdebugcontext', 'psdefaultparametervalues',
        'psedition', 'psemailserver', 'pshome', 'psitem', 'psscriptroot', 'pssenderinfo',
        'pssessionapplicationname', 'pssessionconfigurationname', 'pssessionoption',
        'psuiculture', 'psversiontable', 'pwd', 'shellid', 'stacktrace', 'this', 'true',
        'whatifpreference'
    )) {
        $AutomaticVariableNames[$Name] = $true
    }

    $VariableGroups = @{}

    $Variables = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [VariableExpressionAst]
    }, $ShouldRecurse)

    foreach ($Variable in $Variables) {
        $VariablePath = $Variable.VariablePath

        if (-not $VariablePath.IsVariable -or $VariablePath.IsDriveQualified) {
            continue
        }

        $UserPath = [string] $VariablePath.UserPath
        $ScopeSeparator = $UserPath.LastIndexOf(':')

        $Name = if ($ScopeSeparator -ge 0) {
            $UserPath.Substring($ScopeSeparator + 1)
        } else {
            $UserPath
        }

        if ($Name.Length -le 1 -or $AutomaticVariableNames.ContainsKey($Name)) {
            continue
        }

        $Builder = [System.Text.StringBuilder]::new()
        $CapitalizeNext = $true

        foreach ($Character in $Name.ToCharArray()) {
            if ($Character -in '-', '_') {
                $CapitalizeNext = $true
                continue
            }

            if ($CapitalizeNext) {
                $Character = [char]::ToUpperInvariant($Character)
                $CapitalizeNext = $false
            }

            [void] $Builder.Append($Character)
        }

        $PascalCaseName = $Builder.ToString()

        if ($Name -ceq $PascalCaseName) {
            continue
        }

        if (-not $VariableGroups.ContainsKey($UserPath)) {
            $VariableGroups[$UserPath] = [List[object]]::new()
        }

        $VariableGroups[$UserPath].Add([pscustomobject]@{
            Variable = $Variable
            Name = $Name
            PascalCaseName = $PascalCaseName
        })
    }

    foreach ($Group in $VariableGroups.Values) {
        $Violation = $Group[0].Variable
        $VariableName = $Group[0].Name
        $SuggestedName = $Group[0].PascalCaseName
        $RequiresReview = $false

        foreach ($Character in $VariableName.ToCharArray()) {
            if (-not [char]::IsLetterOrDigit($Character)) {
                $RequiresReview = $true
                break
            }
        }

        $Description = if ($RequiresReview) {
            "Review renaming variable '$VariableName' to '$SuggestedName'."
        } else {
            "Rename variable '$VariableName' to '$SuggestedName'."
        }

        $TextEdits = @(
            foreach ($Entry in $Group) {
                $ExtentText = $Entry.Variable.Extent.Text

                $NameStart = $ExtentText.LastIndexOf(
                    $Entry.Name,
                    [StringComparison]::OrdinalIgnoreCase
                )

                if ($NameStart -lt 0) {
                    throw "Could not locate variable name '$($Entry.Name)' in extent '$ExtentText'."
                }

                $ReplacementText = $ExtentText.Remove($NameStart, $Entry.Name.Length).Insert(
                    $NameStart,
                    $Entry.PascalCaseName
                )

                New-AstTextEdit `
                    -Extent $Entry.Variable.Extent `
                    -ReplacementText $ReplacementText `
                    -Reason $Description
            }
        )

        $Applicability = if ($RequiresReview) { 'Review' } else { 'Safe' }

        $FilePath = if ($Violation.Extent.File) {
            $Violation.Extent.File
        } else {
            '<ScriptBlock>'
        }

        $Correction = New-NitpickCorrection `
            -TextEdit $TextEdits `
            -FilePathOrContext $FilePath `
            -Description $Description `
            -RuleId $RuleId `
            -Applicability $Applicability

        Write-Output (New-NitpickFinding `
            -RuleId $RuleId `
            -Message "Use PascalCase for variable '$VariableName'." `
            -ViolationExtent $Violation.Extent `
            -Severity $Metadata.Severity `
            -Corrections $Correction `
            -ScriptPath $FilePath `
            -Explanation $Metadata.Explanation)
    }
}
