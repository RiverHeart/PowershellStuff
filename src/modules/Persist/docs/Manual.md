# Persist Manual

## Table of Contents

* [Storage](#storage)
* [Finding filesystem items](#finding-filesystem-items)
* [Discovering and loading data files](#discovering-and-loading-data-files)

## Storage

```powershell
Import-Module .\Persist.psd1

$Storage = New-StorageContext -Name 'Nitpick'
Set-StoredItem -Storage $Storage -Name 'Cache' -Value @{ LastUpdated = Get-Date }
$Cache = Get-StoredItem -Storage $Storage -Name 'Cache'
```

By default, contexts are created beneath
`$env:LOCALAPPDATA\Persist\<Name>`. Use `-Publisher` to change the namespace or
`-RootPath` to select another base directory. Stored items use JSON by default;
`-Format CliXml` is also supported. Use `New-StorageContext -Path <directory>`
to store items directly in an exact filesystem directory instead.

`Remove-StoredItem` supports `-WhatIf` and `-Confirm`.

## Finding filesystem items

`Find-Item` searches the children of a starting directory and, by default,
its descendants in depth-first directory order. Use `-SearchMode Breadth`
to search each directory level before the next, or `-Direction Up` to search
ancestor directories. `-MaxDepth 0` searches only the starting directory;
`-1` (the default) is unlimited. `-Name`, `-Include`, and `-Exclude` match
item names using wildcard patterns. An item must match a name pattern and,
when supplied, an include pattern; any exclude match removes it. Each accepts
multiple patterns. These filters and predicates affect results, not the
directories searched.

Upward searches traverse hidden ancestors of the starting directory. Hidden
items in those directories remain excluded unless `-Hidden` is specified.

```powershell
Find-Item -Name '*.json' -Exclude '*.generated.json' -Path $PWD -File -SearchMode Breadth |
    Select-Object -First 1
```

Use `-LiteralPath` for a starting path containing wildcard characters.

## Discovering and loading data files

`Find-DataFile` searches from a directory upward for a literal file name and
returns the nearest file. `-BoundaryPath` stops the search at an ancestor
directory, inclusive; without it, the search includes the filesystem root.
A missing file produces no output.

```powershell
$File = Find-DataFile -Name 'project.psd1' -StartPath $PWD.Path -BoundaryPath $RepositoryRoot
if ($File) {
    $Data = Import-DataFile -LiteralPath $File.FullName
}
```

`Import-DataFile` loads an explicit `.psd1` or `.json` file as a hashtable.
JSON objects become nested hashtables, and arrays retain their shape. The JSON
root must be an object. Missing, unreadable, malformed, and unsupported files
produce errors. Discovery does not select or validate a consumer's data format.
