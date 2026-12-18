<#
.SYNOPSIS
    Constructs a regular expression for the current host's module stub names.

.PARAMETER ModuleName
    Exact module name.

.EXAMPLE
    Get-NitpickModuleStubNamePattern -ModuleName Example

    Returns a pattern matching the current host's Example module stub filenames.

.NOTES
    Examples run in the module's scope.
#>
function Get-NitpickModuleStubNamePattern {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $ModuleName
    )

    $Parts = Get-NitpickModuleStubNameParts -ModuleName $ModuleName
    $VersionPattern = '\d+\.\d+(?:\.\d+){0,2}'
    $Pattern = '^{0}_(?<version>{1})_{2}_{3}\.json$' -f `
        [regex]::Escape($Parts.ModuleToken), $VersionPattern,
        [regex]::Escape($Parts.PSEdition), [regex]::Escape($Parts.PSVersion)

    Write-Output $Pattern
}
