using namespace System.IO

<#
.SYNOPSIS
    Creates a per-user storage context.

.DESCRIPTION
    Creates a named directory beneath LocalApplicationData or uses an exact
    filesystem path, and returns a context for the stored-item commands.

.PARAMETER Name
    Consumer name used as a directory name. This can identify an application,
    module, or other storage user.

.PARAMETER Publisher
    Publisher namespace used as a directory name. Defaults to Persist.

.PARAMETER RootPath
    Base directory for storage. Defaults to the current user's LocalApplicationData directory.

.PARAMETER Path
    Exact filesystem directory for storage. Relative paths resolve from the
    current PowerShell location.

.EXAMPLE
    Create a storage context for Nitpick under the current user's LocalApplicationData directory.

    $Storage = New-StorageContext -Name 'Nitpick'
#>
function New-StorageContext {
    [CmdletBinding(DefaultParameterSetName = 'Named')]
    param (
        [Parameter(Mandatory, ParameterSetName = 'Named')]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(ParameterSetName = 'Named')]
        [ValidateNotNullOrEmpty()]
        [string] $Publisher = 'Persist',

        [Parameter(ParameterSetName = 'Named')]
        [ValidateNotNullOrEmpty()]
        [string] $RootPath = [Environment]::GetFolderPath('LocalApplicationData'),

        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    if ($PSCmdlet.ParameterSetName -eq 'Path') {
        $Provider = $null
        $Drive = $null
        $StoragePath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
            $Path, [ref] $Provider, [ref] $Drive
        )

        if ($Provider.Name -ne 'FileSystem') {
            throw 'Path must use the FileSystem provider.'
        }
    } else {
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

        $Provider = $null
        $Drive = $null
        $BasePath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
            $RootPath, [ref] $Provider, [ref] $Drive
        )

        if ($Provider.Name -ne 'FileSystem') {
            throw 'RootPath must use the FileSystem provider.'
        }

        $StoragePath = [Path]::Combine($BasePath, $Publisher, $Name)
    }

    [void] [Directory]::CreateDirectory($StoragePath)

    Write-Output ([pscustomobject] @{
        PSTypeName = 'Persist.StorageContext'
        Name       = if ($PSCmdlet.ParameterSetName -eq 'Named') { $Name } else { $null }
        Publisher  = if ($PSCmdlet.ParameterSetName -eq 'Named') { $Publisher } else { $null }
        RootPath   = $StoragePath
    })
}
