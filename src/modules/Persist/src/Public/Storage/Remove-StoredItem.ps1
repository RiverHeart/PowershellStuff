<#
.SYNOPSIS
    Removes an item from a storage context.

.PARAMETER Storage
    Storage context created by New-StorageContext.

.PARAMETER Name
    Name of the stored item.

.PARAMETER Format
    Serialization format used to locate the item. Defaults to Json.

.EXAMPLE
    Remove a cached value from a storage context.

    Remove-StoredItem -Storage $Storage -Name 'Cache'
#>
function Remove-StoredItem {
    [CmdletBinding(SupportsShouldProcess)]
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
    if ((Test-Path -LiteralPath $ItemPath -PathType Leaf) -and
        $PSCmdlet.ShouldProcess($ItemPath, 'Remove stored item')
    ) {
        Remove-Item -LiteralPath $ItemPath -Force
    }
}
