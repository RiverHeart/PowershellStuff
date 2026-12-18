using namespace System.IO
using namespace System.Management.Automation

<#
.SYNOPSIS
    Creates or refreshes a cached module command stub.

.DESCRIPTION
    Generates and validates a stub before replacing the cached file, so a failed
    discovery or write does not truncate the previous snapshot. Discovery imports
    trusted modules in a separate runspace and can execute their code.

.PARAMETER Name
    The exact name of the module or core snap-in to inspect.

.PARAMETER CacheDirectory
    The filesystem directory for cached stubs. Defaults to $HOME\.cache\nitpick.

.EXAMPLE
    Create or refresh the stub for a given module and returns its file.

    Update-NitpickModuleStub -Name Microsoft.PowerShell.Core
#>
function Update-NitpickModuleStub {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory,ValueFromPipeline)]
        [ValidateNotNullOrEmpty()]
        [ArgumentCompleter({ Complete-NitpickModule @args })]
        [string] $Name,

        [ValidateNotNullOrEmpty()]
        [string] $CacheDirectory
    )

    begin {
        if (-not $CacheDirectory) {
            $CacheDirectory = Join-Path $HOME '.cache\nitpick'
        }

        $Provider = $null
        $Drive = $null
        $FullDirectory = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
            $CacheDirectory, [ref] $Provider, [ref] $Drive
        )

        if ($Provider.Name -ne 'FileSystem') {
            throw 'CacheDirectory must use the FileSystem provider.'
        }
    }

    process {
        if ([string]::IsNullOrWhiteSpace($Name) -or
            [WildcardPattern]::ContainsWildcardCharacters($Name)
        ) {
            throw 'Name must be a non-empty, exact module name.'
        }

        if (-not (Should-Process $FullDirectory "Refresh the command stub for '$Name'")) {
            return
        }

        [void] [Directory]::CreateDirectory($FullDirectory)
        $TemporaryPath = Join-Path $FullDirectory ('.nitpick-' + [guid]::NewGuid().ToString('N') + '.json')

        try {
            $null = New-NitpickModuleStub `
                -Name $Name `
                -Path $TemporaryPath `
                -Confirm:$false `
                -ErrorAction Stop

            # Keep an array so a single command serializes as a JSON array.
            $Records = @(Read-NitpickModuleStub -Path $TemporaryPath -ErrorAction Stop)

            $Versions = @($Records |
                Where-Object { $_.ModuleName -ieq $Name } |
                ForEach-Object { $_.ModuleVersion } |
                Select-Object -Unique
            )

            $Version = $null

            if ($Versions.Count -ne 1 -or
                -not [version]::TryParse([string] $Versions[0], [ref] $Version)
            ) {
                throw "The generated stub for '$Name' does not identify a single module version."
            }

            $ItemName = ConvertTo-NitpickModuleStubName -Name $Name -Version $Version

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
}
