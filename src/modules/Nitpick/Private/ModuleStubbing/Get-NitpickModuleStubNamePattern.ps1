<#
.SYNOPSIS
    Constructs a regular expression for the current host's module stub names.

.PARAMETER Module
    Exact module name.

.NOTES
    Examples run in the module's scope.

.EXAMPLE
    Return the regular expression pattern for the current host's module stub names.

    Get-NitpickModuleStubNamePattern -Module Example
#>
function Get-NitpickModuleStubNamePattern {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Module
    )

    $Parts = Get-NitpickModuleStubNameParts -Module $Module
    $VersionPattern = '\d+\.\d+(?:\.\d+){0,2}'
    $Pattern = '^{0}_(?<version>{1})_{2}_{3}\.json$' -f `
        [regex]::Escape($Parts.ModuleToken), $VersionPattern,
        [regex]::Escape($Parts.PSEdition), [regex]::Escape($Parts.PSVersion)

    return $Pattern
}
