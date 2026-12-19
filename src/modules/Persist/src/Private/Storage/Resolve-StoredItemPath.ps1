<#
.SYNOPSIS
    Resolves the path to a stored item in a storage context.

.PARAMETER Storage
    Storage context created by New-StorageContext.

.PARAMETER Name
    Stored-item name used as a file name.

.PARAMETER Format
    Serialization format that determines the file extension.

.EXAMPLE
    Resolve a stored item's path from the Persist module's scope.

    $Storage = New-StorageContext -Name 'Nitpick'
    Resolve-StoredItemPath -Storage $Storage -Name 'Cache'

.NOTES
    This example runs in the module's scope because the resolver is private.
#>
function Resolve-StoredItemPath {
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

    if ($Storage.PSObject.TypeNames -notcontains 'Persist.StorageContext') {
        Write-Error 'Storage must be created by New-StorageContext.' -Category InvalidOperation
        return
    }

    if ($Name -in '.', '..' -or
        $Name.IndexOfAny([System.IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
        $Name.EndsWith('.') -or
        $Name.EndsWith(' ')
    ) {
        Write-Error "Storage item name '$Name' is not a valid file name." -Category InvalidArgument
        return
    }

    $Extension = switch ($Format) {
        'CliXml' { 'clixml' }
        'Json' { 'json' }
    }

    Write-Output (Join-Path -Path $Storage.RootPath -ChildPath "$Name.$Extension")
}
