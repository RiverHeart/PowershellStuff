<#
.SYNOPSIS
    Resolves the current user's MDKBootstrap installation directories.

.EXAMPLE
    Get-MDKBootstrapInstallPaths

    Returns the user module directories for the available PowerShell editions.

.NOTES
    Run this example in the ModuleDevKit module scope.
#>
function Get-MDKBootstrapInstallPaths {
    [OutputType([string[]])]
    param()

    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $DocumentsPath = [Environment]::GetFolderPath('MyDocuments')
        if ([string]::IsNullOrWhiteSpace($DocumentsPath)) {
            throw 'The current user Documents directory could not be resolved.'
        }

        $ModuleRoots = @(
            (Join-Path $DocumentsPath 'WindowsPowerShell\Modules')
            (Join-Path $DocumentsPath 'PowerShell\Modules')
        )
    } else {
        $ModuleRoots = @(
            (Join-Path $HOME '.local/share/powershell/Modules')
        )
    }

    foreach ($ModuleRoot in $ModuleRoots) {
        Write-Output -InputObject (Join-Path $ModuleRoot 'MDKBootstrap')
    }
}
