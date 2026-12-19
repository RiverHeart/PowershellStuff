using namespace System.Management.Automation
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Captures metadata for the cmdlets and functions exposed by a module.

.DESCRIPTION
    Projects PowerShell's runtime command metadata to plain data. Call this in
    an isolated runspace because importing a module and
    retrieving parameter metadata can execute module or dynamic-parameter code.

.PARAMETER Name
    The exact name or filesystem path of the module whose commands are captured.

.EXAMPLE
    Get-NitpickModuleMetadata -Name Microsoft.PowerShell.Core

    Returns plain metadata for the core cmdlets. This private helper runs in
    Nitpick's module scope or its isolated discovery runspace.
#>
function Get-NitpickModuleMetadata {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $Name
    )

    <#
    SYNOPSIS
        Skip importing `Microsoft.PowerShell.Core`.

    DESCRIPTION
        In PowerShell, `Microsoft.PowerShell.Core` commands are loaded
        via PSSnapIn rather than a typical module import. A module that has
        been loaded as a PSSnapIn will not return a module object when
        attempting to import it as a module.

        `Get-Command -Module Microsoft.PowerShell.Core`, which we call later,
        still finds commands without importing the module.

    NOTES
        [InitialSessionState] has 2 methods for creating a default session.
        The first is `CreateDefault()`, which populates the session with the
        default set of cmdlets, providers, and modules. The second is
        `CreateDefault2()`, only preloads cmdlets and providers from
        `Microsoft.PowerShell.Core`. Other modules are imported on demand.

        Observed behavior shows that running Import-Module against
        `Microsoft.PowerShell.Core` terminates while other `Microsoft.Powershell.*`
        modules quietly succeed but do not return a module when `-PassThru` is
        is used nor are they registered as loaded modules.
    #>
    $Module = $null
    if ($Name -ieq 'Microsoft.PowerShell.Core') {
        $Commands = @(Get-Command -Module $Name -CommandType Cmdlet, Function |
            Sort-Object -Property Name)
    } else {
        $Module = Import-Module -Name $Name -PassThru -ErrorAction Stop

        if ($null -eq $Module -and $Name -notmatch '[\\/:]') {
            # Built-in modules may already be available without a module object in this runspace.
            $Commands = @(Get-Command -Module $Name -CommandType Cmdlet, Function |
                Sort-Object -Property Name)
        } elseif ($null -eq $Module) {
            throw "Importing module '$Name' did not return a module object."
        } else {
            $Commands = @($Module.ExportedCommands.Values |
                Where-Object { $_.CommandType -in [CommandTypes]::Cmdlet, [CommandTypes]::Function } |
                Sort-Object -Property Name)
        }
    }

    if ($Commands.Count -eq 0) {
        throw "Module '$Name' does not expose any discoverable cmdlets or functions."
    }

    $Aliases = Get-Alias

    foreach ($Command in $Commands) {
        $CommandModuleName = if ($null -ne $Module) { $Module.Name } else { $Command.ModuleName }
        $CommandVersion = if ($null -ne $Module) { $Module.Version } else { $Command.Version }
        $CommandAliases = @(
            foreach ($Alias in $Aliases) {
                if ($Alias.Definition -ine $Command.Name -and
                    $Alias.Definition -ine "$CommandModuleName\$($Command.Name)"
                ) {
                    continue
                }

                $Resolved = $Alias.ResolvedCommand
                if ($Resolved -and $Resolved.CommandType -eq $Command.CommandType -and
                    $Resolved.Name -ieq $Command.Name -and
                    $Resolved.ModuleName -ieq $CommandModuleName
                ) {
                    Write-Output $Alias.Name
                }
            }
        )

        $File = if ($Command.CommandType -eq 'Function') {
            $Command.ScriptBlock.File
        } else {
            $Command.ImplementingType.Assembly.Location
        }

        $StartLine = if ($Command.CommandType -eq 'Function' -and $File) {
            $Command.ScriptBlock.Ast.Extent.StartLineNumber
        } else {
            $null
        }

        $IsAdvancedFunction = $null
        $HasDynamicParameterBlock = $null
        if ($Command -is [FunctionInfo]) {
            $IsAdvancedFunction = $Command.CmdletBinding
            $FunctionAst = $Command.ScriptBlock.Ast
            $FunctionBody = if ($FunctionAst -is [FunctionDefinitionAst]) {
                $FunctionAst.Body
            } elseif ($FunctionAst -is [ScriptBlockAst]) {
                $FunctionAst
            } else {
                $null
            }

            if ($null -ne $FunctionBody) {
                $HasDynamicParameterBlock = $null -ne $FunctionBody.DynamicParamBlock
            }
        }

        $ParameterSets = $Command.ParameterSets
        $Parameters = @(
            foreach ($Entry in @($Command.Parameters.GetEnumerator() | Sort-Object -Property Key)) {
                $Parameter = $Entry.Value
                if ($Parameter.IsDynamic) { continue }

                $Values = $null
                $IgnoreCase = $null
                $ValidateSets = @($Parameter.Attributes | Where-Object {
                    $_ -is [ValidateSetAttribute]
                })

                if ($ValidateSets.Count -eq 1) {
                    $Values = @($ValidateSets[0].ValidValues)
                    $IgnoreCase = $ValidateSets[0].IgnoreCase
                }

                $Bindings = @(
                    foreach ($Set in $ParameterSets) {
                        foreach ($SetParameter in $Set.Parameters) {
                            if ($SetParameter.Name -ine $Parameter.Name -or $SetParameter.IsDynamic) {
                                continue
                            }

                            $Position = if ($SetParameter.Position -ne [int]::MinValue) {
                                $SetParameter.Position
                            } else {
                                $null
                            }

                            Write-Output ([pscustomobject]@{
                                ParameterSetName = $Set.Name
                                IsMandatory = $SetParameter.IsMandatory
                                Position = $Position
                                ValueFromPipeline = $SetParameter.ValueFromPipeline
                                ValueFromPipelineByPropertyName = $SetParameter.ValueFromPipelineByPropertyName
                                ValueFromRemainingArguments = $SetParameter.ValueFromRemainingArguments
                            })
                        }
                    }
                )

                Write-Output ([pscustomobject]@{
                    Name = $Parameter.Name
                    TypeName = $Parameter.ParameterType.FullName
                    Aliases = @($Parameter.Aliases)
                    ValidateSet = $Values
                    ValidateSetIgnoreCase = $IgnoreCase
                    ParameterSets = $Bindings
                })
            }
        )

        Write-Output ([pscustomobject]@{
            Name = $Command.Name
            CommandType = $Command.CommandType.ToString()
            ModuleName = $CommandModuleName
            ModuleVersion = [string] $CommandVersion
            File = $File
            StartLine = $StartLine
            Aliases = $CommandAliases
            DefaultParameterSet = $Command.DefaultParameterSet
            IsAdvancedFunction = $IsAdvancedFunction
            HasDynamicParameterBlock = $HasDynamicParameterBlock
            Parameters = $Parameters
        })
    }
}
