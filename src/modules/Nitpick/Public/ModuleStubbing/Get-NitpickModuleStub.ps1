using namespace System.Management.Automation

<#
.SYNOPSIS
    Finds and validates an existing cached module command stub.

.DESCRIPTION
    Looks only in the cache for the current PowerShell edition and version.
    No module discovery, import, or refresh is performed. Multiple cached module
    versions require an explicit version. The returned file can be used as StubPath.

.PARAMETER ModuleName
    Exact module name.

.PARAMETER ModuleVersion
    Exact module version. Omit only when one cached version exists.

.PARAMETER CacheDirectory
    Filesystem cache directory. Defaults to $HOME\.cache\nitpick.

.EXAMPLE
    Get-NitpickModuleStub -ModuleName Microsoft.PowerShell.Core

    Returns the validated cached file, or an actionable error if unavailable.
#>
function Get-NitpickModuleStub {
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $ModuleName,

        [version] $ModuleVersion,

        [ValidateNotNullOrEmpty()]
        [string] $CacheDirectory = (Join-Path $HOME '.cache\nitpick')
    )

    if ([string]::IsNullOrWhiteSpace($ModuleName) -or
        [WildcardPattern]::ContainsWildcardCharacters($ModuleName)
    ) {
        throw 'ModuleName must be a non-empty, exact module name.'
    }

    $Provider = $null
    $Drive = $null
    $Directory = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
        $CacheDirectory, [ref] $Provider, [ref] $Drive
    )
    if ($Provider.Name -ne 'FileSystem') {
        throw 'CacheDirectory must use the FileSystem provider.'
    }

    $Pattern = Get-NitpickModuleStubNamePattern -ModuleName $ModuleName
    $Candidates = @(
        if ([System.IO.Directory]::Exists($Directory)) {
            foreach ($File in Get-ChildItem -LiteralPath $Directory -File -ErrorAction Stop) {
                if ($File.Name -match $Pattern) {
                    $ParsedVersion = $null
                    if ([version]::TryParse($Matches.version, [ref] $ParsedVersion) -and
                        (-not $PSBoundParameters.ContainsKey('ModuleVersion') -or
                            $ParsedVersion -eq $ModuleVersion)
                    ) {
                        $File
                    }
                }
            }
        }
    )

    if ($Candidates.Count -eq 0) {
        throw ("No cached stub for '$ModuleName' matching this PowerShell host and requested version " +
            "exists in '$Directory'. Run Update-NitpickModuleStub -ModuleName '$ModuleName' " +
            "-CacheDirectory '$Directory'.")
    }

    if ($Candidates.Count -gt 1) {
        throw "Multiple cached stubs for '$ModuleName' match in '$Directory'. Specify -ModuleVersion to disambiguate."
    }

    $File = $Candidates[0]
    $null = $File.Name -match $Pattern
    $ExpectedVersion = [version] $Matches.version

    try {
        $Records = @(Read-NitpickCommandStub -Path $File.FullName -ErrorAction Stop)
        foreach ($Record in $Records) {
            $RecordVersion = $null

            if ($Record.ModuleName -ine $ModuleName -or
                -not [version]::TryParse([string] $Record.ModuleVersion, [ref] $RecordVersion) -or
                $RecordVersion -ne $ExpectedVersion
            ) {
                throw 'Command module name or version does not match the cache filename.'
            }
        }
    } catch {
        throw ("Cached stub '$($File.FullName)' is invalid: $($_.Exception.Message) " +
            "Refresh it with Update-NitpickModuleStub -ModuleName '$ModuleName' -CacheDirectory '$Directory'.")
    }

    Write-Output $File
}
