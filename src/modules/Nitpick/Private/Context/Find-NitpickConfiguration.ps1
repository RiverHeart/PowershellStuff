<#
.SYNOPSIS
    Finds the nearest Nitpick configuration above the current directory.

.DESCRIPTION
    Finds the nearest Nitpick configuration above the current directory.

    Prefers nitpick.config.psd1 over nitpick.psd1 in the same directory. A
    recognized module manifest is not a configuration, so its Secondary is
    considered before searching farther upward. Invalid data is reported rather
    than skipped.

.PARAMETER StartPath
    Filesystem directory where discovery begins.

.EXAMPLE
    Find-NitpickConfiguration -StartPath $PWD.Path

    Returns the nearest configuration file and its data, if present.

.NOTES
    This private helper is called in Nitpick's module scope.
#>
function Find-NitpickConfiguration {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $StartPath
    )

    $File =
        Persist\Find-Item `
            -Name 'nitpick.config.psd1', 'nitpick.psd1' `
            -Direction Up `
            -File `
            -LiteralPath $StartPath `
            -UseNamePrecedence `
            -Predicate{
                # Account for Nitpick's own module directory
                if ($_.Name -eq 'nitpick.psd1') {
                    $Parent = $_.Directory
                    $IsModuleDir = Test-Path -LiteralPath "$Parent\nitpick.psm1"
                    if ($IsModuleDir) {
                        return $false
                    }
                }

                return $true
            } |
        Select-Object -First 1

    if (-not $File) { return }

    $Data = Read-NitpickConfiguration -LiteralPath $File.FullName -Raw

    return [pscustomobject] @{
        File = $File
        Data = $Data
    }
}
