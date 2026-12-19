<#
.SYNOPSIS
    Reads an item from a storage context.

.DESCRIPTION
    Deserializes an item from the supplied storage context. JSON is used by
    default. A missing item returns no output.

.PARAMETER Storage
    Storage context created by New-StorageContext.

.PARAMETER Name
    Name of the stored item.

.PARAMETER Format
    Serialization format used to read the item. Defaults to Json.

.EXAMPLE
    Read a cached value from a storage context.

    $Cache = Get-StoredItem -Storage $Storage -Name 'Cache'
#>
function Get-StoredItem {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [psobject] $Storage,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [ValidateSet('CliXml', 'Json')]
        [string] $Format = 'Json'
    )

    $ItemPath = Resolve-StoredItemPath -Storage $Storage -Name $Name -Format $Format
    if (-not (Test-Path -LiteralPath $ItemPath -PathType Leaf)) {
        return
    }

    switch ($Format) {
        'CliXml' {
            Write-Output (Import-Clixml -LiteralPath $ItemPath -ErrorAction Stop)
        }
        'Json' {
            Write-Output ([System.IO.File]::ReadAllText($ItemPath) | ConvertFrom-Json -ErrorAction Stop)
        }
    }
}
