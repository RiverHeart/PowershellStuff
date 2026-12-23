using namespace System.Collections
using namespace System.Collections.Generic
using namespace System.Management.Automation
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects command invocations with apparently invalid parameters.

.DESCRIPTION
    Uses an explicitly configured or cached command stub to examine known commands without
    importing the analyzed command's module. Detects apparent missing mandatory
    parameters and, for suitable functions, named parameters absent from the
    stub. Calls with uncertain binding, such as splatting or incoming pipeline
    input, are excluded. Runtime defaults and command shadowing can affect the
    actual invocation.

.PARAMETER ScriptBlockAst
    The parsed target to inspect.

.PARAMETER Context
    RuleSettings.StubPath identifies the command metadata JSON file and takes
    precedence over ModuleName, ModuleVersion, and CacheDirectory settings.
    Otherwise ModuleName selects a cached stub, optionally with ModuleVersion
    and CacheDirectory.
    RuleBehavior.SearchNestedScriptBlocks controls traversal.

.PARAMETER Details
    Returns rule metadata instead of findings.

.EXAMPLE
    Test-InvalidCommandInvocation -ScriptBlockAst { Test-ModuleManifest }.Ast -Context @{
        RuleSettings = @{ StubPath = '.\Core.json' }
    }

    Reports an apparently missing mandatory parameter when Core.json is a stub
    generated for Microsoft.PowerShell.Core.
#>
function Test-InvalidCommandInvocation {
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

    #region Rule metadata and settings
    $Command = $PSCmdlet.MyInvocation.MyCommand
    $RuleName = $Command.Noun
    $RuleId = "Nitpick/$RuleName"
    $Schema = @{
        StubPath = @{ Type = 'String'; Default = '' }
        ModuleName = @{ Type = 'String'; Default = '' }
        ModuleVersion = @{ Type = 'String'; Default = '' }
        CacheDirectory = @{ Type = 'String'; Default = '' }
    }

    $Metadata = [pscustomobject]@{
        Name = $RuleName
        CommandName = $Command.Name
        Category = 'Correctness'
        Description = 'Detects known command invocations with apparently missing or unknown parameters.'
        Severity = 'Warning'
        Explanation = 'Verify the call and configured stub for missing or unknown parameters.'
        Settings = $Schema
        Applicability = {
            param([IDictionary] $Context)

            return [bool] ($Context.RuleSettings.StubPath -ne '' -or
                $Context.RuleSettings.ModuleName -ne '' -or
                $Context.RuleSettings.ModuleVersion -ne '' -or
                $Context.RuleSettings.CacheDirectory -ne '')
        }
    }

    if ($Details) {
        Write-Output $Metadata
        return
    }

    $Settings = if ($null -ne $Context -and $Context.Contains('RuleSettings')) {
        $Context.RuleSettings
    } else {
        @{}
    }

    $Schema = ConvertTo-NitpickRuleSettingsSchema `
        -Settings $Schema `
        -RuleId $RuleId

    $Effective = ConvertTo-NitpickEffectiveRuleSettings `
        -Schema $Schema `
        -Values $Settings `
        -RuleId $RuleId `
        -ErrorAction Stop

    $Behavior = $Context.RuleBehavior
    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }
    #endregion

    #region Resolve and index command metadata
    if ($Effective.StubPath -ne '') {
        $StubPath = $Effective.StubPath
    } else {
        if ($Effective.ModuleName -eq '') {
            throw "Set RuleSettings.StubPath or RuleSettings.ModuleName to a command metadata stub for '$RuleId'."
        }

        $Lookup = @{ Name = $Effective.ModuleName; ErrorAction = 'Stop' }
        if ($Effective.ModuleVersion -ne '') {
            try {
                $Lookup.Version = [version] $Effective.ModuleVersion
            } catch {
                throw "RuleSettings.ModuleVersion must be a valid module version for '$RuleId'."
            }
        }

        if ($Effective.CacheDirectory -ne '') {
            $Lookup.CacheDirectory = $Effective.CacheDirectory
        }

        $StubPath = (Get-NitpickModuleStub @Lookup).FullName
    }

    $Records = Read-NitpickModuleStub -Path $StubPath -ErrorAction Stop
    $Index = @{}

    foreach ($Record in $Records) {
        $Names = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        [void] $Names.Add($Record.Name)
        [void] $Names.Add("$($Record.ModuleName)\$($Record.Name)")

        foreach ($Alias in $Record.Aliases) { [void] $Names.Add($Alias) }

        foreach ($Name in $Names) {
            if (-not $Index.ContainsKey($Name)) {
                $Index[$Name] = [List[object]]::new()
            }

            $Index[$Name].Add($Record)
        }
    }
    #endregion

    #region Collect possible command shadowing
    $Shadowed = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $Definitions = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [FunctionDefinitionAst]
    }, $true)

    foreach ($Definition in $Definitions) {
        [void] $Shadowed.Add(($Definition.Name -replace '^(?:global|local|script|private):', ''))
    }

    $UnknownAlias = $false
    $AliasCommands = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [CommandAst] -and
        $Node.GetCommandName() -in 'Set-Alias', 'New-Alias', 'sal', 'nal'
    }, $true)

    foreach ($AliasCommand in $AliasCommands) {
        $Elements = $AliasCommand.FindAll({
            param($Node)

            $Node -is [StringConstantExpressionAst] -or
            $Node -is [VariableExpressionAst] -or
            $Node -is [ExpandableStringExpressionAst] -or
            $Node -is [SubExpressionAst]
        }, $false)

        foreach ($Element in $Elements) {
            if ($Element -is [StringConstantExpressionAst]) {
                [void] $Shadowed.Add($Element.Value)
            } else {
                $UnknownAlias = $true
            }
        }
    }

    $AliasItems = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [CommandAst] -and $Node.GetCommandName() -in 'Set-Item', 'New-Item', 'si', 'ni'
    }, $true)

    foreach ($AliasItem in $AliasItems) {
        $Paths = $AliasItem.FindAll({
            param($Node)

            $Node -is [StringConstantExpressionAst] -and $Node.Value -match '^alias:\\?(.+)$'
        }, $false)

        foreach ($Path in $Paths) {
            $AliasName = $Path.Value -replace '^alias:\\?', ''

            if ([WildcardPattern]::ContainsWildcardCharacters($AliasName)) {
                $UnknownAlias = $true
            } else {
                [void] $Shadowed.Add($AliasName)
            }
        }
    }
    #endregion

    #region Find invocations in the requested scope
    $Invocations = $ScriptBlockAst.FindAll({
        param($Node)
        $Node -is [CommandAst]
    }, $ShouldRecurse)
    #endregion

    foreach ($Invocation in $Invocations) {
        #region Exclude invocations with uncertain command resolution or binding
        $Name = $Invocation.GetCommandName()

        if (-not $Name -or $Invocation.InvocationOperator -ne [TokenKind]::Unknown -or
            -not $Index.ContainsKey($Name) -or $Index[$Name].Count -ne 1
        ) {
            continue
        }

        if ($Name -notlike '*\*' -and ($UnknownAlias -or $Shadowed.Contains($Name))) {
            continue
        }

        $Pipeline = $Invocation.Parent

        if ($Pipeline -is [PipelineAst] -and
            -not [object]::ReferenceEquals($Pipeline.PipelineElements[0], $Invocation)
        ) {
            continue
        }

        if (@($Invocation.CommandElements | Where-Object {
            ($_.Extent.Text -eq '--%' -and $_ -is [StringConstantExpressionAst]) -or
            ($_.Extent.Text -eq '--' -and $_ -is [CommandParameterAst])
        }).Count -gt 0) {
            continue
        }
        #endregion

        #region Determine whether unknown parameters can be reported
        $Record = $Index[$Name][0]
        $CanReportUnknown = $Record.CommandType -eq 'Function' -and
            $null -ne $Record.PSObject.Properties['IsAdvancedFunction'] -and
            $Record.IsAdvancedFunction -eq $true -and
            $null -ne $Record.PSObject.Properties['HasDynamicParameterBlock'] -and
            $Record.HasDynamicParameterBlock -eq $false -and
            $Record.Parameters.Count -gt 0

        if ($CanReportUnknown) {
            foreach ($Parameter in $Record.Parameters) {
                if ($Parameter.ParameterSets.Count -eq 0) {
                    $CanReportUnknown = $false
                    break
                }

                foreach ($Binding in $Parameter.ParameterSets) {
                    $Remaining = $Binding.PSObject.Properties['ValueFromRemainingArguments']
                    if ($null -eq $Remaining -or $Remaining.Value -isnot [bool] -or $Remaining.Value) {
                        $CanReportUnknown = $false
                        break
                    }
                }

                if (-not $CanReportUnknown) { break }
            }
        }

        if ($CanReportUnknown -and @($Invocation.FindAll({
            param($Node)

            $Node -is [VariableExpressionAst] -and $Node.Splatted
        }, $false)).Count -gt 0) {
            $CanReportUnknown = $false
        }
        #endregion

        #region Match supplied arguments to stub parameters
        $Supplied = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $PositionalCount = 0
        $Uncertain = $false
        $UnknownParameter = $null

        for ($i = 1; $i -lt $Invocation.CommandElements.Count; $i++) {
            $Element = $Invocation.CommandElements[$i]
            if ($Element -is [VariableExpressionAst] -and $Element.Splatted) {
                $Uncertain = $true
                break
            }

            if ($Element -isnot [CommandParameterAst]) {
                if ($Element -isnot [ExpressionAst]) { $Uncertain = $true; break }
                $PositionalCount++
                continue
            }

            $Matches = @(
                foreach ($Parameter in $Record.Parameters) {
                    if ($Parameter.Name -ieq $Element.ParameterName -or
                        $Element.ParameterName -in $Parameter.Aliases
                    ) {
                        Write-Output $Parameter
                    }
                }
            )

            if ($Matches.Count -eq 0) {
                $Matches = @(
                    foreach ($Parameter in $Record.Parameters) {
                        $Candidates = @($Parameter.Name) + @($Parameter.Aliases)

                        foreach ($Candidate in $Candidates) {
                            if ($Candidate.StartsWith($Element.ParameterName, [StringComparison]::OrdinalIgnoreCase)) {
                                Write-Output $Parameter
                                break
                            }
                        }
                    }
                )
            }

            if ($Matches.Count -eq 0 -and $CanReportUnknown) {
                $UnknownParameter = $Element
            }

            if ($Matches.Count -ne 1 -or -not $Matches[0].TypeName -or
                -not $Supplied.Add($Matches[0].Name)
            ) {
                $Uncertain = $true
                break
            }

            $IsSwitch = $Matches[0].TypeName -eq 'System.Management.Automation.SwitchParameter'
            if (-not $IsSwitch -and $null -eq $Element.Argument) {
                $i++

                if ($i -ge $Invocation.CommandElements.Count -or
                    $Invocation.CommandElements[$i] -isnot [ExpressionAst] -or
                    ($Invocation.CommandElements[$i] -is [VariableExpressionAst] -and
                        $Invocation.CommandElements[$i].Splatted)
                ) {
                    $Uncertain = $true
                    break
                }
            }
        }
        #endregion

        #region Report unknown parameters or skip uncertain binding
        if ($Uncertain) {
            if ($null -ne $UnknownParameter) {
                $FilePath = if ($Invocation.Extent.File) { $Invocation.Extent.File } else { '<ScriptBlock>' }
                $ParameterName = $UnknownParameter.ParameterName
                $Message = "Parameter '-$ParameterName' is not in the configured stub for '$Name'; " +
                    'verify the call and refresh the stub if needed.'

                New-NitpickFinding `
                    -RuleId $RuleId `
                    -Message $Message `
                    -ViolationExtent $UnknownParameter.Extent `
                    -Severity $Metadata.Severity `
                    -ScriptPath $FilePath `
                    -Explanation 'The stub may be outdated and does not contain a matching parameter or alias.'
            }

            continue
        }
        #endregion

        #region Check viable parameter sets for missing mandatory parameters
        $SetNames = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

        foreach ($Parameter in $Record.Parameters) {
            foreach ($Binding in $Parameter.ParameterSets) {
                [void] $SetNames.Add($Binding.ParameterSetName)
            }
        }

        $ViableSets = 0
        $PossiblyComplete = $false

        foreach ($SetName in $SetNames) {
            $Available = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $MissingCount = 0

            foreach ($Parameter in $Record.Parameters) {
                foreach ($Binding in $Parameter.ParameterSets) {
                    if ($Binding.ParameterSetName -ine $SetName) { continue }

                    [void] $Available.Add($Parameter.Name)

                    if ($Binding.IsMandatory -eq $true -and -not $Supplied.Contains($Parameter.Name)) {
                        $MissingCount++
                    }
                }
            }

            if (@($Supplied | Where-Object { -not $Available.Contains($_) }).Count -gt 0) {
                continue
            }

            $ViableSets++

            if ($MissingCount -le $PositionalCount) {
                $PossiblyComplete = $true
                break
            }
        }

        if ($ViableSets -eq 0 -or $PossiblyComplete) { continue }
        #endregion

        #region Report missing mandatory parameters
        $FilePath = if ($Invocation.Extent.File) { $Invocation.Extent.File } else { '<ScriptBlock>' }
        $Message = "Command '$Name' appears to be missing mandatory parameters; " +
            'verify the call and runtime parameter defaults.'
        $Explanation = 'A mandatory parameter may be missing. Verify the call, the active parameter set, ' +
            'and runtime parameter defaults.'

        New-NitpickFinding `
            -RuleId $RuleId `
            -Message $Message `
            -ViolationExtent $Invocation.CommandElements[0].Extent `
            -Severity $Metadata.Severity `
            -ScriptPath $FilePath `
            -Explanation $Explanation
        #endregion
    }
}
