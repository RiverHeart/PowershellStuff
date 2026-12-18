<#
.SYNOPSIS
    Gets the shared components of a module stub cache name.

.PARAMETER ModuleName
    Exact module name.

.EXAMPLE
    Get-NitpickModuleStubNameParts -ModuleName Example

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
        [string] $ModuleName
    )

    $Parts = [pscustomobject] @{
        ModuleToken = [uri]::EscapeDataString($ModuleName.ToLowerInvariant())
        PSEdition = [string] $PSVersionTable.PSEdition
        PSVersion = [string] $PSVersionTable.PSVersion
    }

    return $Parts
}
