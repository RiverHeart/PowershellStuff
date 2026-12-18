<#
.SYNOPSIS
    Constructs the stable cache item name for a module stub.

.PARAMETER ModuleName
    Exact module name.

.PARAMETER ModuleVersion
    Module version represented by the stub.

.EXAMPLE
    Get-NitpickModuleStubName -ModuleName Example -ModuleVersion 1.0

    Returns the cache item name for the current host. Run in Nitpick's module scope.
#>
function Get-NitpickModuleStubName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ModuleName,

        [Parameter(Mandatory)]
        [version] $ModuleVersion
    )

    $Parts = Get-NitpickModuleStubNameParts -ModuleName $ModuleName
    return '{0}_{1}_{2}_{3}' -f $Parts.ModuleToken, $ModuleVersion, $Parts.PSEdition,
        $Parts.PSVersion
}
