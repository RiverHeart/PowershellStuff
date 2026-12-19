<#
.SYNOPSIS
    Gets the shared components of a module stub cache name.

.PARAMETER Module
    Exact module name.

.EXAMPLE
    Get-NitpickModuleStubNameParts -Module Example

    Returns the normalized module token and current PowerShell host identity.

.NOTES
    Examples run in the module's scope.
#>
function Get-NitpickModuleStubNameParts {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Module
    )

    $Parts = [pscustomobject] @{
        ModuleToken = [uri]::EscapeDataString($Module.ToLowerInvariant())
        PSEdition = [string] $PSVersionTable.PSEdition
        PSVersion = [string] $PSVersionTable.PSVersion
    }

    return $Parts
}
