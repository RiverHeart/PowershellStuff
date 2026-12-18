using namespace System.IO
using namespace System.Management.Automation

<#
.SYNOPSIS
    Creates or refreshes a cached module command stub.

.DESCRIPTION
    Generates and validates a stub before replacing the cached file, so a failed
    discovery or write does not truncate the previous snapshot. Discovery imports
    trusted modules in a separate runspace and can execute their code.

.PARAMETER ModuleName
    The exact name of the module or core snap-in to inspect.

.PARAMETER CacheDirectory
    The filesystem directory for cached stubs. Defaults to $HOME\.cache\nitpick.

.EXAMPLE
    Update-NitpickModuleStub -ModuleName Microsoft.PowerShell.Core

    Creates or refreshes the cached Core stub and returns its file.
#>
function Update-NitpickModuleStub {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ArgumentCompleter({ Complete-NitpickModule @args })]
        [string] $ModuleName,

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
    $FullDirectory = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
        $CacheDirectory, [ref] $Provider, [ref] $Drive
    )

    if ($Provider.Name -ne 'FileSystem') {
        throw 'CacheDirectory must use the FileSystem provider.'
    }

    if (-not (Should-Process $FullDirectory "Refresh the command stub for '$ModuleName'")) {
        return
    }

    [void] [Directory]::CreateDirectory($FullDirectory)
    $TemporaryPath = Join-Path $FullDirectory ('.nitpick-' + [guid]::NewGuid().ToString('N') + '.json')

    try {
        $null = New-NitpickModuleStub `
            -ModuleName $ModuleName `
            -Path $TemporaryPath `
            -Confirm:$false `
            -ErrorAction Stop

        $Records = @(Read-NitpickCommandStub -Path $TemporaryPath -ErrorAction Stop)

        $Versions = @($Records |
            Where-Object { $_.ModuleName -ieq $ModuleName } |
            ForEach-Object { $_.ModuleVersion } |
            Select-Object -Unique
        )

        $Version = $null

        if ($Versions.Count -ne 1 -or
            -not [version]::TryParse([string] $Versions[0], [ref] $Version)
        ) {
            throw "The generated stub for '$ModuleName' does not identify a single module version."
        }

        $SafeName = [uri]::EscapeDataString($ModuleName.ToLowerInvariant())
        $ItemName = '{0}_{1}_{2}_{3}' -f $SafeName, $Version, $PSVersionTable.PSEdition,
            $PSVersionTable.PSVersion

        $Storage = Persist\New-StorageContext -Path $FullDirectory -ErrorAction Stop
        Persist\Set-StoredItem `
            -Storage $Storage `
            -Name $ItemName `
            -Value $Records `
            -Depth 10 `
            -ErrorAction Stop

        $Destination = Join-Path $FullDirectory "$ItemName.json"

        Write-Output (Get-Item -LiteralPath $Destination -ErrorAction Stop)
    } finally {
        if ([File]::Exists($TemporaryPath)) {
            [File]::Delete($TemporaryPath)
        }
    }
}
