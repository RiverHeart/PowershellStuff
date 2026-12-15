using namespace System.Management.Automation

<#
.SYNOPSIS
    Captures metadata for the cmdlets and functions exposed by a module.

.DESCRIPTION
    Projects PowerShell's runtime command metadata to plain data. Call this in
    an isolated runspace because importing a module and
    retrieving parameter metadata can execute module or dynamic-parameter code.

.PARAMETER ModuleName
    The exact name of the module whose commands are captured.

.EXAMPLE
    Get-NitpickCommandMetadata -ModuleName Microsoft.PowerShell.Core

    Returns plain metadata for the core cmdlets. This private helper runs in
    Nitpick's module scope or its isolated discovery runspace.
#>
function Get-NitpickCommandMetadata {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ModuleName
    )

    if ($ModuleName -ine 'Microsoft.PowerShell.Core') {
        Import-Module -Name $ModuleName -ErrorAction Stop
    }

    $Commands = @(Get-Command -Module $ModuleName -CommandType Cmdlet, Function |
        Sort-Object -Property Name)

    if ($Commands.Count -eq 0) {
        throw "Module '$ModuleName' does not expose any discoverable cmdlets or functions."
    }

    $Aliases = Get-Alias

    foreach ($Command in $Commands) {
        $CommandAliases = @(
            foreach ($Alias in $Aliases) {
                if ($Alias.Definition -ine $Command.Name -and
                    $Alias.Definition -ine "$($Command.ModuleName)\$($Command.Name)"
                ) {
                    continue
                }

                $Resolved = $Alias.ResolvedCommand
                if ($Resolved -and $Resolved.CommandType -eq $Command.CommandType -and
                    $Resolved.Name -ieq $Command.Name -and
                    $Resolved.ModuleName -ieq $Command.ModuleName
                ) {
                    Write-Output $Alias.Name
                }
            }
        )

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
            ModuleName = $Command.ModuleName
            ModuleVersion = [string] $Command.Version
            File = $File
            StartLine = $StartLine
            Aliases = $CommandAliases
            DefaultParameterSet = $Command.DefaultParameterSet
            Parameters = $Parameters
        })
    }
}
