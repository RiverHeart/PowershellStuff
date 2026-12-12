<#
.SYNOPSIS
    Prepends PSModulePathExtra entries to the current session's PSModulePath.

.DESCRIPTION
    Uses the platform path separator to read PSModulePathExtra and preserves
    its order and precedence over installed modules. Repeated calls do not
    duplicate entries.

.EXAMPLE
    Init-LocalDev

    Adds the configured extra module paths to the start of PSModulePath.
#>
function Initialize-LocalDev {
    [CmdletBinding()]
    [Alias('Init-LocalDev')]
    param()

    if ([string]::IsNullOrWhiteSpace($env:PSModulePathExtra)) {
        throw 'PSModulePathExtra is not set. Configure it with one or more module directories before running Init-LocalDev.'
    }

    $Separator = [IO.Path]::PathSeparator
    $Comparer = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        [StringComparer]::OrdinalIgnoreCase
    } else {
        [StringComparer]::Ordinal
    }
    $ExtraPaths = @(
        $env:PSModulePathExtra -split [regex]::Escape($Separator) |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    if ($ExtraPaths.Count -eq 0) {
        throw 'PSModulePathExtra does not contain any module directories.'
    }

    $Seen = [Collections.Generic.HashSet[string]]::new($Comparer)
    $Paths = @(
        foreach ($Path in @($ExtraPaths) + @($env:PSModulePath -split [regex]::Escape($Separator))) {
            if (-not [string]::IsNullOrWhiteSpace($Path) -and $Seen.Add($Path)) {
                Write-Output $Path
            }
        }
    )
    $env:PSModulePath = $Paths -join $Separator
}

Export-ModuleMember `
    -Function 'Initialize-LocalDev' `
    -Alias 'Init-LocalDev'
