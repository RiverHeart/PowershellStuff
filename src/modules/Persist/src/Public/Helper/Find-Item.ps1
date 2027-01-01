using namespace System.Collections.Generic
using namespace System.Management.Automation

<#
.SYNOPSIS
    Finds items in the filesystem starting from a given path.

.DESCRIPTION
    Searches children of the starting directory and then its descendants or
    ancestors. Downward searches can visit directories depth-first or
    breadth-first. Name, include and exclude patterns, item type, and an
    optional predicate filter the results without preventing descent into
    nonmatching directories.

    Upward searches traverse hidden ancestors even when hidden items are
    excluded from the results.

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

.PARAMETER AttributesToSkip
    One or more file attributes to skip during the search.

.PARAMETER BufferSize
    Size of the buffer used when reading files.

.PARAMETER StatisticsVariable
    Variable to store search statistics, including total, matched, and skipped items.

.PARAMETER UseNamePrecedence
    Use name precedence when sorting items in the same directory.

.PARAMETER File
    Return files only.

.PARAMETER Directory
    Return directories only.

.PARAMETER Hidden
    Include hidden items in results. Same behavior as the `-Force` switch in `Get-ChildItem`
    which means it also includes system files but `Hidden` is easier for users to understand.

.PARAMETER CaseSensitive
    Perform a case-sensitive match against item names.

.PARAMETER IgnoreInaccessible
    Ignore items that cannot be accessed due to permissions or other errors.

.NOTES
    I've made this as performant as I can without making it completely unreadable and
    over-complicated (though it certainly tries). One of the primary issues is that
    we're doing a lot of filtering in PowerShell so we can keep track of which items
    have been seen during the search process instead of ripping through files as
    quickly as possible.

    I considered a `-StopAtFirst` switch which would terminate searching after
    finding the first match but figured it was better to rely on
    `Find-Item 'Foo' | Select-Object -First 1` instead.

.EXAMPLE
    Return all files matching `*.txt` in the current directory and its descendants.

    Find-Item -Name '*.txt' -File

.EXAMPLE
    Find all `*.psd1` files that are valid module manifests.

    Find-Item -Name '*.psd1' -File -Predicate {
        Test-ModuleManifest -Path $_.FullName -ErrorAction SilentlyContinue
    }

.EXAMPLE
    Return all hidden files and directories recursively from the current directory
    and store the search statistics in a variable.

    Find-Item -Hidden -StatisticsVariable ([ref] $stats)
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

        [Parameter(HelpMessage = "Specify the file attributes to skip during the search.")]
        [FileAttributes] $AttributesToSkip = [FileAttributes]::Hidden,

        [Parameter(HelpMessage = "Specify the buffer size for reading file system entries.")]
        [int] $BufferSize,

        [Parameter(HelpMessage='Variable to store search statistics.')]
        [ref] $StatisticsVariable,

        [Parameter(HelpMessage='Use name precedence when sorting items in the same directory.')]
        [switch] $UseNamePrecedence,

        [Parameter(HelpMessage='Return files only.')]
        [switch] $File,

        [Parameter(HelpMessage='Return directories only.')]
        [switch] $Directory,

        [Parameter(HelpMessage='When specified, include hidden items in the search.')]
        [Alias('Force')]
        [switch] $Hidden,

        [Parameter(HelpMessage='Enable case-sensitive matching for item names.')]
        [switch] $CaseSensitive,

        [Parameter(HelpMessage='Ignore items that cannot be accessed (e.g., due to permissions, locks, junctions).')]
        [switch] $IgnoreInaccessible
    )

    # MARK: BEGIN BLK
    begin {
        $AccumulatedPaths = [List[string]]::new()
        $ParentCmdlet = $PSCmdlet

        if ($File -and $Directory) {
            Write-Error 'Cannot specify both -File and -Directory.'
            return
        }

        if ($Direction -eq 'Up' -and $SearchMode -eq 'Breadth') {
            Write-Error 'Breadth-first search is not supported when searching upwards.'
            return
        }

        if ($Predicate) { $PSVars = [List[psvariable]]::new() }

        if ($PSBoundParameters.ContainsKey('AttributesToSkip') -and
            $AttributesToSkip.HasFlag([FileAttributes]::Hidden) -and
            $Hidden
        ) {
            Write-Error 'Cannot specify both -Hidden and include Hidden in AttributesToSkip.'
            return
        }

        if ($Hidden) {
            # This should evaluate to `None` if only Hidden was being skipped.
            $AttributesToSkip = $AttributesToSkip -band -bnot [FileAttributes]::Hidden
        }

        if ($PSEdition -eq 'Desktop' -and $PSBoundParameters.ContainsKey('BufferSize')) {
            Write-Warning '`-BufferSize` is only valid in PowerShell Core and will be ignored.'
        }

        $Statistics = @{
            TotalItems = 0
            TotalFiles = 0
            TotalDirectories = 0
            MatchedItems = 0
            SkippedItems = 0
        }
    }

    # MARK: PROCESS BLK
    process {
        if ($PSCmdlet.ParameterSetName -eq 'Path') {
            $ResolvedPaths = Resolve-Path -Path $Path
        } else {
            $ResolvedPaths = Resolve-Path -LiteralPath $LiteralPath
        }

        foreach ($ResolvedPath in $ResolvedPaths) {
            # Only track the container, which will be enumerated for child items.
            if (Test-Path $ResolvedPath -PathType Container) {
                $Statistics.TotalDirectories++
            }
            $AccumulatedPaths.Add($ResolvedPath.Path)
        }

        $Results = [List[object]]::new()
    }

    # MARK: END BLK
    end {
        $Pending = [LinkedList[object]]::new()

        foreach ($ResolvedPath in $AccumulatedPaths) {
            [void] $Pending.AddLast(@{
                Path = $ResolvedPath
                Depth = $CurrentDepth
            })
        }

        while ($Pending.Count -gt 0) {
            $Current = $Pending.First.Value
            $Pending.RemoveFirst()
            Write-Debug "Path: $($Current.Path) | Depth: $($Current.Depth)"

            $ChildDirectories = [List[string]]::new()
            $Results.Clear()

            $ResolvedItem = Get-Item `
                -LiteralPath $Current.Path `
                -Force:($Hidden -or $Direction -eq 'Up')

            # Lazy evaluation of child items to avoid unnecessary enumeration until needed.
            $GetItems = if ($ResolvedItem.PSIsContainer) {
                {
                    try {
                        if ($PSEdition -eq 'Core') {
                            $Options = New-Object 'System.IO.EnumerationOptions'

                            # NOTE: AttributesToSkip defaults to skipping hidden and system files.
                            # We are purposefully not skipping any files so we can track them and
                            # will filter them later.
                            $Options.AttributesToSkip = [FileAttributes]::None
                            $Options.BufferSize = $BufferSize
                            $Options.IgnoreInaccessible =
                                $IgnoreInaccessible -or $ErrorAction -eq 'SilentlyContinue'

                            $ResolvedItem.EnumerateFileSystemInfos('*', $Options)
                        } else {
                            $ResolvedItem.EnumerateFileSystemInfos()
                        }
                    } catch [UnauthorizedAccessException] {
                        if (-not $IgnoreInaccessible) {
                            $ParentCmdlet.WriteError($_)
                        }
                    }
                }.GetNewClosure()
            } else {
                { $ResolvedItem }.GetNewClosure()
            }

            # MARK: PROCESS ITEMS

            foreach ($Item in & $GetItems) {
                $SkipByAttribute = ($Item.Attributes -band $AttributesToSkip) -ne 0
                $SkipDotName = -not $Hidden -and $Item.Name.StartsWith('.')

                if ($SkipByAttribute -or $SkipDotName) {
                    $Statistics.SkippedItems++
                    continue
                }

                $IsDirectory = $Item -is [DirectoryInfo]
                if ($IsDirectory) {
                    $Statistics.TotalDirectories++
                } else {
                    $Statistics.TotalFiles++
                }

                if ($Direction -eq 'Down' -and $IsDirectory) {
                    $ChildDirectories.Add($Item.FullName)
                }

                $IsValidType =
                    (-not $File -and -not $Directory) -or
                    ($File -and -not $IsDirectory) -or
                    ($Directory -and $IsDirectory)

                if (-not $IsValidType) {
                    $Statistics.SkippedItems++
                    continue
                }

                # Check if the item's name matches any of the specified patterns.
                # If it does, store the index of the matching pattern in $MatchIndex
                # so it can be used for same directory sorting precedence.
                $NameMatches = $false
                $MatchIndex = -1

                foreach ($Pattern in $Name) {
                    if (($CaseSensitive -and $Item.Name -clike $Pattern) -or
                        (-not $CaseSensitive -and $Item.Name -like $Pattern)
                    ) {
                        $NameMatches = $true
                        $MatchIndex = $Name.IndexOf($Pattern)
                        break
                    }
                }

                if (-not $NameMatches) {
                    $Statistics.SkippedItems++
                    continue
                }

                $IsIncluded = -not $Include

                foreach ($Pattern in $Include) {
                    if (($CaseSensitive -and $Item.Name -clike $Pattern) -or
                        (-not $CaseSensitive -and $Item.Name -like $Pattern)
                    ) {
                        $IsIncluded = $true
                        break
                    }
                }

                if (-not $IsIncluded) {
                    $Statistics.SkippedItems++
                    continue
                }

                $IsExcluded = $false

                foreach ($Pattern in $Exclude) {
                    if (($CaseSensitive -and $Item.Name -clike $Pattern) -or
                        (-not $CaseSensitive -and $Item.Name -like $Pattern)
                    ) {
                        $IsExcluded = $true
                        break
                    }
                }

                if ($IsExcluded) {
                    $Statistics.SkippedItems++
                    continue
                }

                if ($Predicate) {
                    Write-Debug "Evaluating predicate for item: $($Item.FullName)"
                    $PSVars.Clear()
                    $PSVars.Add([PSVariable]::new('_', $Item))
                    $PSVars.Add([PSVariable]::new('PSItem', $Item))
                }

                $PassesPredicate = -not $Predicate -or $Predicate.InvokeWithContext($null, $PSVars)

                if (-not $PassesPredicate) {
                    $Statistics.SkippedItems++
                    continue
                }

                $Statistics.MatchedItems++

                if ($UseNamePrecedence) {
                    $Results.Add([pscustomobject] @{
                        Item = $Item
                        MatchIndex = $MatchIndex
                    })
                } else {
                    # Avoiding sorting when not using name precedence for speed.
                    Write-Output $Item
                }
            }

            # Output results based on name precedence. Avoiding explicit `Write-Output`
            # for speed.
            if ($UseNamePrecedence) {
                $Results |
                    Sort-Object -Property @{
                        Expression = { if ($UseNamePrecedence) { $_.MatchIndex } else { -1 } }
                    } |
                    Select-Object -ExpandProperty Item
            }

            $Statistics.TotalItems = $Statistics.TotalFiles + $Statistics.TotalDirectories

            Write-Debug "Items processed: $($Statistics.TotalItems) | Hits: $($Results.Count)"

            # MARK: TRAVERSAL

            if ($MaxDepth -ne -1 -and $Current.Depth -ge $MaxDepth) {
                Write-Debug "Reached maximum depth of $MaxDepth at path: $($Current.Path)"
                continue
            }

            $NextDepth = $Current.Depth + 1

            if ($Direction -eq 'Up') {
                $Parent = Split-Path -LiteralPath $Current.Path

                if ($Parent) {
                    [void] $Pending.AddFirst(@{
                        Path = $Parent
                        Depth = $NextDepth
                    })
                }
            } elseif ($SearchMode -eq 'Breadth') {
                foreach ($Child in $ChildDirectories) {
                    [void] $Pending.AddLast(@{
                        Path = $Child
                        Depth = $NextDepth
                    })
                }
            } else {
                for ($Index = $ChildDirectories.Count - 1; $Index -ge 0; $Index--) {
                    [void] $Pending.AddFirst(@{
                        Path = $ChildDirectories[$Index]
                        Depth = $NextDepth
                    })
                }
            }
        }

        if ($StatisticsVariable) {
            $StatisticsVariable.Value = $Statistics
        }
    }
}
