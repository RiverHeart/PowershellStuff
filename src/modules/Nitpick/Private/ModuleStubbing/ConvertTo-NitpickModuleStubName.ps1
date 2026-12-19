<#
.SYNOPSIS
    Constructs the stable cache item name for a module stub.

.PARAMETER Name
    Exact module name.

.PARAMETER Version
    Module version represented by the stub.

.EXAMPLE
    ConvertTo-NitpickModuleStubName -Name Example -Version 1.0

    Returns the cache item name for the current host. Run in Nitpick's module scope.
#>
function ConvertTo-NitpickModuleStubName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Name,

        [Parameter(Mandatory)]
        [version] $Version
    )

    $Parts = Get-NitpickModuleStubNameParts -Module $Name
    return '{0}_{1}_{2}_{3}' -f $Parts.ModuleToken, $Version, $Parts.PSEdition,
        $Parts.PSVersion
}
