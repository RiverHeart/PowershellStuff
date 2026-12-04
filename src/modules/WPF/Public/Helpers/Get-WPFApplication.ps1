<#
.SYNOPSIS
    Finds available WPF application modules.

.DESCRIPTION
    Lists modules tagged WPFApplication without importing them.

.PARAMETER Name
    Optional module name or name pattern to search for.

.EXAMPLE
    Get-WPFApplication -Name MyApp

    Lists available WPF application modules named MyApp.
#>
function Get-WPFApplication {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string] $Name
    )

    $GetParameters = @{ ListAvailable = $true }
    if ($PSBoundParameters.ContainsKey('Name')) {
        $GetParameters.Name = $Name
    }

    Get-Module @GetParameters |
        Where-Object { $_.Tags -contains 'WPFApplication' } |
        Write-Output
}
