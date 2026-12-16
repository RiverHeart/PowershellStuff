using namespace System.IO

<#
.SYNOPSIS
    Creates a per-user storage context.

.DESCRIPTION
    Creates a named directory beneath LocalApplicationData and returns a
    context that can be used with the stored-item commands.

.PARAMETER Name
    Consumer name used as a directory name. This can identify an application,
    module, or other storage user.

.PARAMETER Publisher
    Publisher namespace used as a directory name. Defaults to Persist.

.PARAMETER RootPath
    Base directory for storage. Defaults to the current user's LocalApplicationData directory.

.EXAMPLE
    Create a storage context for Nitpick under the current user's LocalApplicationData directory.

    $Storage = New-StorageContext -Name 'Nitpick'
#>
function New-StorageContext {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [ValidateNotNullOrEmpty()]
        [string] $Publisher = 'Persist',

        [ValidateNotNullOrEmpty()]
        [string] $RootPath = [Environment]::GetFolderPath('LocalApplicationData')
    )

    foreach ($Segment in @($Publisher, $Name)) {
        if ($Segment -in '.', '..' -or
            $Segment.IndexOfAny([Path]::GetInvalidFileNameChars()) -ge 0 -or
            $Segment.EndsWith('.') -or
            $Segment.EndsWith(' ')
        ) {
            Write-Error "Storage path segment '$Segment' is not a valid directory name." -Category InvalidArgument
            return
        }
    }

    $StoragePath = [Path]::Combine($RootPath, $Publisher, $Name)
    $null = New-Item -Path $StoragePath -ItemType Directory -Force

    Write-Output ([pscustomobject] @{
        PSTypeName = 'Persist.StorageContext'
        Name       = $Name
        Publisher  = $Publisher
        RootPath   = $StoragePath
    })
}
