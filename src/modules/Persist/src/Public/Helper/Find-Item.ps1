using namespace System.Collections.Generic

<#
.SYNOPSIS
    Finds items in the filesystem starting from a given path.

.DESCRIPTION
    Searches children of the starting directory and then its descendants or
    ancestors. Downward searches can visit directories depth-first or
    breadth-first. Name, include and exclude patterns, item type, and an
    optional predicate filter the results without preventing descent into
    nonmatching directories.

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

.PARAMETER Include
    One or more wildcard patterns; an item's name must match at least one.

.PARAMETER Exclude
    One or more wildcard patterns; items matching any pattern are omitted.

.PARAMETER UseNamePrecedence
    Use name precedence when sorting items in the same directory.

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
    Find all `*.psd1` files that are valid module manifests.

    Find-Item -Name '*.psd1' -File -Predicate {
        Test-ModuleManifest -Path $_.FullName -ErrorAction SilentlyContinue
    }
#>
function Find-Item {
    [CmdletBinding(DefaultParameterSetName='Path')]
    [OutputType([System.IO.FileInfo], [System.IO.DirectoryInfo])]
    param(
        [Parameter(Mandatory,Position=0)]
        [SupportsWildcards()]
        [ValidateNotNullOrEmpty()]
        [string[]] $Name,

        [Parameter(Position=1, HelpMessage='Optional scriptblock called with each item as its argument.')]
        [Scriptblock] $Predicate,

        [Parameter(ValueFromPipeline, ParameterSetName='Path')]
        [SupportsWildcards()]
        [string] $Path = $PWD,

        [Parameter(ValueFromPipelineByPropertyName, ParameterSetName='LiteralPath')]
        [Alias('PSPath')]
        [string] $LiteralPath = $PWD,

        [Parameter(HelpMessage='Search direction: Up for ancestors, Down for descendants.')]
        [ValidateSet('Up', 'Down')]
        [string] $Direction = 'Down',

        [Parameter(HelpMessage='Maximum number of directory levels to move from the starting directory. Zero searches its immediate children only; -1 means unlimited.')]
        [ValidateRange(-1, [uint32]::MaxValue)]
        [int] $MaxDepth = -1,

        [Parameter(DontShow)]
        [uint32] $CurrentDepth,

        [Parameter(HelpMessage='Directory traversal order for downward searches: Depth (default) or Breadth.')]
        [ValidateSet('Depth', 'Breadth')]
        [string] $SearchMode = 'Depth',

        [SupportsWildcards()]
        [string[]] $Include,

        [SupportsWildcards()]
        [string[]] $Exclude,

        [Parameter(HelpMessage='Use name precedence when sorting items in the same directory.')]
        [switch] $UseNamePrecedence,

        [Parameter(HelpMessage='Return files only.')]
        [switch] $File,

        [Parameter(HelpMessage='Return directories only.')]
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

        if ($Predicate) {
            $PSVars = [List[psvariable]]::new()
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

            Get-ChildItem -LiteralPath $Current.Path -Force |
                ForEach-Object {
                    $ItemsProcessed++

                    if ($Direction -eq 'Down' -and $_.PSIsContainer) {
                        $ChildDirectories.Add($_.PSPath)
                    }

                    $IsValidType =
                        (-not $File -and -not $Directory) -or
                        ($File -and -not $_.PSIsContainer) -or
                        ($Directory -and $_.PSIsContainer)

                    if (-not $IsValidType) { return }

                    # Check if the item's name matches any of the specified patterns.
                    # If it does, store the index of the matching pattern in $MatchIndex
                    # so it can be used for same directory sorting precedence.
                    $NameMatches = $false
                    $MatchIndex = -1
                    foreach ($Pattern in $Name) {
                        if ($_.Name -like $Pattern) {
                            $NameMatches = $true
                            $MatchIndex = $Name.IndexOf($Pattern)
                            break
                        }
                    }

                    if (-not $NameMatches) { return }
                    $IsIncluded = -not $Include

                    foreach ($Pattern in $Include) {
                        if ($_.Name -like $Pattern) {
                            $IsIncluded = $true
                            break
                        }
                    }

                    if (-not $IsIncluded) { return }
                    $IsExcluded = $false

                    foreach ($Pattern in $Exclude) {
                        if ($_.Name -like $Pattern) {
                            $IsExcluded = $true
                            break
                        }
                    }

                    if ($IsExcluded) { return }

                    if ($Predicate) {
                        Write-Debug "Evaluating predicate for item: $($_.FullName)"
                        $PSVars.Clear()
                        $PSVars.Add([PSVariable]::new('_', $_))
                        $PSVars.Add([PSVariable]::new('PSItem', $_))
                    }

                    $PassesPredicate = -not $Predicate -or $Predicate.InvokeWithContext($null, $PSVars)

                    if (-not $PassesPredicate) { return }

                    $Hits++
                    Write-Output ([pscustomobject] @{
                        Item = $_
                        MatchIndex = $MatchIndex
                    })
                } |
                Sort-Object -Property @{
                    Expression = { if ($UseNamePrecedence) { $_.MatchIndex } else { -1 } }
                } |
                Select-Object -ExpandProperty Item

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
