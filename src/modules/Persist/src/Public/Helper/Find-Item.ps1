using namespace System.Collections.Generic

<#
.SYNOPSIS
    Finds items in the filesystem starting from a given path.

.DESCRIPTION
    Searches children of the starting directory and then its descendants or
    ancestors. Downward searches can visit directories depth-first or
    breadth-first. Name patterns, item type, and an optional predicate filter
    the results without preventing descent into nonmatching directories.

.PARAMETER Name
    One or more wildcard patterns to match against each item's name.

.PARAMETER Predicate
    Optional scriptblock called with each item as its argument.

.PARAMETER Path
    Starting directory or wildcard path. Defaults to the current location.

.PARAMETER LiteralPath
    Starting directory interpreted literally, including wildcard characters.

.PARAMETER Direction
    Search downward through descendants or upward through ancestors.

.PARAMETER MaxDepth
    Maximum number of directory levels to move from the starting directory.
    Zero searches its immediate children only; -1 means unlimited.

.PARAMETER CurrentDepth
    Initial depth, primarily for internal use.

.PARAMETER SearchMode
    Directory traversal order for downward searches: Depth (default) or Breadth.

.PARAMETER File
    Return files only.

.PARAMETER Directory
    Return directories only.

.NOTES
    Considered a `-StopAtFirst` switch to stop after finding the first match
    but probably better to use `Find-Item 'Foo' | Select-Object -First 1`
    so that idea was discarded.

.EXAMPLE
    Return all files matching `*.txt` in the current directory and its descendants.

    Find-Item -Name '*.txt' -File

.EXAMPLE
    Return the first file matching `foobar.json` searching upwards from
    the current directory.

    Find-Item -Name 'foobar.json' -File -Direction Up | Select-Object -First 1
#>
function Find-Item {
    [CmdletBinding(DefaultParameterSetName='Path')]
    [OutputType([System.IO.FileInfo], [System.IO.DirectoryInfo])]
    param(
        [Parameter(Mandatory,Position=0)]
        [SupportsWildcards()]
        [ValidateNotNullOrEmpty()]
        [string[]] $Name,

        [Parameter(Position=1)]
        [Scriptblock] $Predicate,

        [Parameter(ValueFromPipeline, ParameterSetName='Path')]
        [SupportsWildcards()]
        [string] $Path = $PWD,

        [Parameter(ValueFromPipelineByPropertyName, ParameterSetName='LiteralPath')]
        [Alias('PSPath')]
        [string] $LiteralPath = $PWD,

        [ValidateSet('Up', 'Down')]
        [string] $Direction = 'Down',

        [ValidateRange(-1, [uint32]::MaxValue)]
        [int] $MaxDepth = -1,

        [Parameter(DontShow)]
        [uint32] $CurrentDepth,

        [ValidateSet('Depth', 'Breadth')]
        [string] $SearchMode = 'Depth',

        [switch] $File,
        [switch] $Directory
    )

    begin {
        $AccumulatedPaths = [List[string]]::new()

        if ($File -and $Directory) {
            throw 'Cannot specify both -File and -Directory.'
        }

        if ($Direction -eq 'Up' -and $SearchMode -eq 'Breadth') {
            throw 'Breadth-first search is not supported when searching upwards.'
        }
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Path') {
            $ResolvedPaths = Resolve-Path -Path $Path
        } else {
            $ResolvedPaths = Resolve-Path -LiteralPath $LiteralPath
        }

        foreach ($ResolvedPath in $ResolvedPaths) {
            $AccumulatedPaths.Add($ResolvedPath.Path)
        }
    }

    end {
        $Pending = [LinkedList[object]]::new()

        foreach ($ResolvedPath in $AccumulatedPaths) {
            [void] $Pending.AddLast(@{ Path = $ResolvedPath; Depth = $CurrentDepth })
        }

        while ($Pending.Count -gt 0) {
            $Current = $Pending.First.Value
            $Pending.RemoveFirst()
            Write-Debug "Path: $($Current.Path) | Depth: $($Current.Depth)"

            $ChildDirectories = [List[string]]::new()
            $Hits = 0
            $ItemsProcessed = 0

            foreach ($Item in (Get-ChildItem -LiteralPath $Current.Path -Force)) {
                $ItemsProcessed++

                if ($Direction -eq 'Down' -and $Item.PSIsContainer) {
                    $ChildDirectories.Add($Item.PSPath)
                }

                $IsValidType =
                    (-not $File -and -not $Directory) -or
                    ($File -and -not $Item.PSIsContainer) -or
                    ($Directory -and $Item.PSIsContainer)

                $NameMatches = $false

                foreach ($Pattern in $Name) {
                    if ($Item.Name -like $Pattern) {
                        $NameMatches = $true
                        break
                    }
                }

                $PassesPredicate = -not $Predicate -or $Predicate.Invoke($Item)

                if ($NameMatches -and $IsValidType -and $PassesPredicate) {
                    $Hits++
                    Write-Output $Item
                }
            }

            Write-Debug "Items processed: $ItemsProcessed | Hits: $Hits"

            if ($MaxDepth -ne -1 -and $Current.Depth -ge $MaxDepth) {
                Write-Debug "Reached maximum depth of $MaxDepth at path: $($Current.Path)"
                continue
            }

            $NextDepth = $Current.Depth + 1

            if ($Direction -eq 'Up') {
                $Parent = Split-Path -LiteralPath $Current.Path

                if ($Parent) {
                    [void] $Pending.AddFirst(@{ Path = $Parent; Depth = $NextDepth })
                }
            } elseif ($SearchMode -eq 'Breadth') {
                foreach ($Child in $ChildDirectories) {
                    [void] $Pending.AddLast(@{ Path = $Child; Depth = $NextDepth })
                }
            } else {
                for ($Index = $ChildDirectories.Count - 1; $Index -ge 0; $Index--) {
                    [void] $Pending.AddFirst(@{ Path = $ChildDirectories[$Index]; Depth = $NextDepth })
                }
            }
        }
    }
}
