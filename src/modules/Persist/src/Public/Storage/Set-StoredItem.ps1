using namespace System.IO

<#
.SYNOPSIS
    Writes an item to a storage context.

.DESCRIPTION
    Serializes a value to a temporary file and atomically replaces the stored
    item. JSON is used by default. Concurrent writes to the same item are
    rejected.

.PARAMETER Storage
    Storage context created by New-StorageContext.

.PARAMETER Name
    Name of the stored item.

.PARAMETER Value
    Value to serialize.

.PARAMETER Format
    Serialization format used to write the item. Defaults to Json.

.PARAMETER Depth
    Maximum JSON serialization depth. Defaults to 10.

.EXAMPLE
    Save a value to a storage context as JSON.

    Set-StoredItem -Storage $Storage -Name 'Cache' -Value $Cache
#>
function Set-StoredItem {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [psobject] $Storage,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Value,

        [ValidateSet('CliXml', 'Json')]
        [string] $Format = 'Json',

        [ValidateRange(1, 100)]
        [int] $Depth = 10
    )

    $ItemPath = Resolve-StoredItemPath `
        -Storage $Storage `
        -Name $Name `
        -Format $Format `
        -ErrorAction Stop

    $LockPath = "$ItemPath.lock"
    $TemporaryPath = "$ItemPath.$([guid]::NewGuid().ToString('N')).tmp"
    $BackupPath = "$ItemPath.$([guid]::NewGuid().ToString('N')).bak"
    $LockStream = $null

    try {
        try {
            $LockStream = [File]::Open(
                $LockPath,
                [FileMode]::OpenOrCreate,
                [FileAccess]::ReadWrite,
                [FileShare]::None
            )
        } catch [IOException] {
            Write-Error "Storage item '$Name' is currently being written by another process." -Category ResourceBusy
            return
        }

        switch ($Format) {
            'CliXml' {
                Export-Clixml `
                    -InputObject $Value `
                    -LiteralPath $TemporaryPath `
                    -ErrorAction Stop
            }
            'Json' {
                $Json = ConvertTo-Json `
                    -InputObject $Value `
                    -Depth $Depth `
                    -ErrorAction Stop

                [File]::WriteAllText($TemporaryPath, $Json)
            }
        }

        if (Test-Path -LiteralPath $ItemPath -PathType Leaf) {
            [File]::Replace($TemporaryPath, $ItemPath, $BackupPath)
        } else {
            [File]::Move($TemporaryPath, $ItemPath)
        }
    } finally {
        if ($null -ne $LockStream) {
            $LockStream.Dispose()
        }

        if (Test-Path -LiteralPath $TemporaryPath) {
            Remove-Item -LiteralPath $TemporaryPath -Force
        }

        if (Test-Path -LiteralPath $BackupPath) {
            Remove-Item -LiteralPath $BackupPath -Force
        }
    }
}
