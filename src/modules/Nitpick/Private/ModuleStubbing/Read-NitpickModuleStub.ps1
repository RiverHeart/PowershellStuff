using namespace System.Collections.Generic
using namespace System.Management.Automation

<#
.SYNOPSIS
    Reads and validates a module metadata stub needed for static invocation checks.

.DESCRIPTION
    Rejects malformed or incomplete binding data rather than treating missing
    metadata as evidence that an invocation is valid or invalid.

.PARAMETER Path
    Literal path to the JSON array produced by New-NitpickModuleStub.

.EXAMPLE
    Read the module metadata stub from the specified JSON file.

    Read-NitpickModuleStub -Path '.\Core.json'
#>
function Read-NitpickModuleStub {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    try {
        $Resolved = Resolve-Path -LiteralPath $Path -ErrorAction Stop
        if ($Resolved.Provider.Name -ne 'FileSystem') {
            throw 'The stub must be a filesystem file.'
        }

        $Json = Get-Content -LiteralPath $Resolved.ProviderPath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($Json) -or -not $Json.TrimStart().StartsWith('[')) {
            throw 'The stub must contain a JSON array.'
        }

        $Records = @(ConvertFrom-Json -InputObject $Json -ErrorAction Stop | ForEach-Object { $_ })
        if ($Records.Count -eq 0) { throw 'The stub contains no command records.' }

        $CommandNames = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

        foreach ($Record in $Records) {
            if ($Record -isnot [pscustomobject] -or
                $Record.Name -isnot [string] -or [string]::IsNullOrWhiteSpace($Record.Name) -or
                $Record.ModuleName -isnot [string] -or [string]::IsNullOrWhiteSpace($Record.ModuleName) -or
                $Record.CommandType -notin 'Cmdlet', 'Function' -or
                $Record.Aliases -isnot [array] -or $Record.Parameters -isnot [array]
            ) {
                throw 'Each command must have a name, module, Cmdlet or Function type, aliases array, and parameters array.'
            }

            if (-not $CommandNames.Add("$($Record.ModuleName)\$($Record.Name):$($Record.CommandType)")) {
                throw "Command '$($Record.ModuleName)\$($Record.Name)' of type '$($Record.CommandType)' occurs more than once."
            }

            foreach ($CapabilityName in 'IsAdvancedFunction', 'HasDynamicParameterBlock') {
                $Capability = $Record.PSObject.Properties[$CapabilityName]
                if ($null -ne $Capability -and $null -ne $Capability.Value -and
                    $Capability.Value -isnot [bool]
                ) {
                    throw "Command '$($Record.Name)' has invalid '$CapabilityName' metadata."
                }
            }

            foreach ($Alias in $Record.Aliases) {
                if ($Alias -isnot [string] -or [string]::IsNullOrWhiteSpace($Alias)) {
                    throw "Command '$($Record.Name)' has an invalid alias."
                }
            }

            $ParameterNames = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

            foreach ($Parameter in $Record.Parameters) {
                if ($Parameter -isnot [pscustomobject] -or
                    $Parameter.Name -isnot [string] -or
                    [string]::IsNullOrWhiteSpace($Parameter.Name) -or
                    -not $Parameter.PSObject.Properties['TypeName'] -or
                    ($null -ne $Parameter.TypeName -and $Parameter.TypeName -isnot [string]) -or
                    $Parameter.Aliases -isnot [array] -or $Parameter.ParameterSets -isnot [array]
                ) {
                    throw "Command '$($Record.Name)' has invalid parameter metadata."
                }

                if (-not $ParameterNames.Add($Parameter.Name)) {
                    throw "Command '$($Record.Name)' repeats parameter '$($Parameter.Name)'."
                }

                foreach ($Alias in $Parameter.Aliases) {
                    if ($Alias -isnot [string] -or [string]::IsNullOrWhiteSpace($Alias)) {
                        throw "Parameter '$($Parameter.Name)' has an invalid alias."
                    }
                }

                $SetNames = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

                foreach ($Binding in $Parameter.ParameterSets) {
                    if ($Binding -isnot [pscustomobject] -or
                        $Binding.ParameterSetName -isnot [string] -or
                        [string]::IsNullOrWhiteSpace($Binding.ParameterSetName) -or
                        -not $Binding.PSObject.Properties['IsMandatory'] -or
                        ($null -ne $Binding.IsMandatory -and $Binding.IsMandatory -isnot [bool])
                    ) {
                        throw "Parameter '$($Parameter.Name)' has invalid parameter-set metadata."
                    }

                    if (-not $SetNames.Add($Binding.ParameterSetName)) {
                        throw "Parameter '$($Parameter.Name)' repeats parameter set '$($Binding.ParameterSetName)'."
                    }
                }
            }
        }
    } catch {
        $Exception = [System.ArgumentException]::new(
            "Invalid command metadata stub '$Path': $($_.Exception.Message)", $_.Exception
        )

        $PSCmdlet.ThrowTerminatingError([ErrorRecord]::new(
            $Exception, 'NitpickInvalidCommandStub', [ErrorCategory]::InvalidData, $Path
        ))
    }

    return $Records
}
