using namespace System.Collections.Generic
using namespace System.IO

<#
.SYNOPSIS
    Finds the nearest file with a given name in a directory or its ancestors.

.DESCRIPTION
    Searches from StartPath upward, including BoundaryPath when specified.
    Returns the first matching file or no output when there is no match.
    BoundaryPath must be StartPath or one of its ancestors. Without a boundary,
    the search includes the filesystem root.

.PARAMETER Name
    Literal file name to find, without a directory path.

.PARAMETER StartPath
    Existing filesystem directory where the search begins. Defaults to the
    current PowerShell location.

.PARAMETER BoundaryPath
    Existing ancestor directory at which the search stops, inclusive.

.EXAMPLE
    Find the nearest project manifest without searching above the current directory.

    Find-DataFile -Name 'project.psd1' -StartPath $PWD.Path -BoundaryPath $PWD.Path

    Returns its FileInfo if it exists in the current directory.
#>
function Find-DataFile {
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [ValidateNotNullOrEmpty()]
        [string] $StartPath = (Get-Location).Path,

        [ValidateNotNullOrEmpty()]
        [string] $BoundaryPath
    )

    if ($Name -in '.', '..' -or
        $Name.IndexOfAny([Path]::GetInvalidFileNameChars()) -ge 0 -or
        [Path]::GetFileName($Name) -ne $Name
    ) {
        throw "Name '$Name' must be a file name without a directory path."
    }

    $Start = Get-Item -LiteralPath $StartPath -Force -ErrorAction Stop

    if ($Start -isnot [DirectoryInfo]) {
        throw "StartPath '$StartPath' must be a filesystem directory."
    }

    $Boundary = $null

    if ($PSBoundParameters.ContainsKey('BoundaryPath')) {
        $Boundary = Get-Item -LiteralPath $BoundaryPath -Force -ErrorAction Stop

        if ($Boundary -isnot [DirectoryInfo]) {
            throw "BoundaryPath '$BoundaryPath' must be a filesystem directory."
        }
    }

    $Directories = [List[DirectoryInfo]]::new()
    $Current = $Start
    $ReachedBoundary = $false

    $Comparison = if ([Path]::DirectorySeparatorChar -eq '\') {
        [StringComparison]::OrdinalIgnoreCase
    } else {
        [StringComparison]::Ordinal
    }

    while ($null -ne $Current) {
        $Directories.Add($Current)

        if ($null -ne $Boundary -and
            $Current.FullName.Equals($Boundary.FullName, $Comparison)
        ) {
            $ReachedBoundary = $true
            break
        }

        $Current = $Current.Parent
    }

    if ($null -ne $Boundary -and -not $ReachedBoundary) {
        throw "BoundaryPath '$BoundaryPath' must be StartPath or an ancestor of it."
    }

    foreach ($Directory in $Directories) {
        $Candidate = Join-Path -Path $Directory.FullName -ChildPath $Name

        if (Test-Path -LiteralPath $Candidate -PathType Leaf -ErrorAction Stop) {
            return (Get-Item -LiteralPath $Candidate -Force -ErrorAction Stop)
        }
    }
}
