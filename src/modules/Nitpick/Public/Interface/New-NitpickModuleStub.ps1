using namespace System.IO
using namespace System.Management.Automation
using namespace System.Text

<#
.SYNOPSIS
    Writes a JSON snapshot of a module's cmdlet metadata.

.DESCRIPTION
    Discovers cmdlets and reads their parameter metadata in a separate runspace,
    then writes data-only Nitpick command snapshots to a JSON array. Functions and
    dynamic parameters are not included. Discovery can import trusted modules and
    execute their initialization or dynamic metadata code in the runspace.

.PARAMETER ModuleName
    The exact name of the module or core snap-in to inspect.

.PARAMETER Path
    The output JSON file. Its parent directory must already exist.

.PARAMETER Force
    Replaces an existing output file.

.NOTES
    Not using `Set-Content` or `Add-Content` for the reasons below:

    * Using `FileMode.CreateNew` prevents overwriting even if a file appears after
    the initial existence check. `Set-Content` would not provide the same guarantee.
    * `StreamWriter` writes UTF-8 without a BOM consistently on PowerShell 5.1 and 7.

.EXAMPLE
    Create a new Nitpick module stub for the specified module.

    New-NitpickModuleStub -ModuleName Microsoft.PowerShell.Core -Path .\Core.json
#>
function New-NitpickModuleStub {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ArgumentCompleter({ Complete-NitpickModule @args })]
        [string] $ModuleName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [switch] $Force
    )

    if ([string]::IsNullOrWhiteSpace($ModuleName) -or
        [WildcardPattern]::ContainsWildcardCharacters($ModuleName)
    ) {
        throw 'ModuleName must be a non-empty, exact module name.'
    }

    $Provider = $null
    $Drive = $null
    $FullPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
        $Path, [ref] $Provider, [ref] $Drive
    )

    if ($Provider.Name -ne 'FileSystem') {
         Write-Error 'Path must use the FileSystem provider.'
         return
    }

    if (Test-Path -LiteralPath $Path -PathType Container) {
        Write-Error "The specified path '$Path' is a directory. Please provide a file path."
        return
    }

    if ([File]::Exists($FullPath) -and -not $Force) {
        Write-Error "The output file '$FullPath' already exists. Use -Force to replace it."
        return
    }

    if (-not (Should-Process $FullPath "Write cmdlet metadata for '$ModuleName'")) {
        return
    }

    $HelperPath = Join-Path $script:ModuleRoot 'Private\Get-NitpickBinaryCommandMetadata.ps1'
    $PowerShell = [PowerShell]::Create()

    try {
        [void] $PowerShell.AddScript({
            param($MetadataHelper, $TargetModule)

            $ErrorActionPreference = 'Stop'
            . $MetadataHelper
            Get-NitpickBinaryCommandMetadata -ModuleName $TargetModule
        }).AddArgument($HelperPath).AddArgument($ModuleName)

        $Data = @($PowerShell.Invoke())

        if ($PowerShell.HadErrors) {
            $Messages = @(
                $PowerShell.Streams.Error | ForEach-Object { $_.ToString() }
            ) -join '; '

            throw "Failed to discover cmdlets for '$ModuleName': $Messages"
        }
    } finally {
        if ($PowerShell) { $PowerShell.Dispose() }
    }

    $Snapshots = @(
        foreach ($CommandData in $Data) {
            Write-Output ([NitpickCommandMetadata] $CommandData)
        }
    )

    try {
        $Json = ConvertTo-Json -InputObject $Snapshots -Depth 10
    } catch {
        Write-Error "Failed to convert snapshots to JSON: $_"
        return
    }

    try {
        $Mode = if ($Force) { [FileMode]::Create } else { [FileMode]::CreateNew }

        $Stream = [File]::Open($FullPath, $Mode, [FileAccess]::Write, [FileShare]::None)
    } catch {
        Write-Error "Failed to open file '$FullPath' for writing: $_"
        return
    }

    try {
        $Writer = [StreamWriter]::new($Stream, [UTF8Encoding]::new($false))
        $Writer.Write($Json)
    } finally {
        if ($Writer) { $Writer.Dispose() }
        if ($Stream) { $Stream.Dispose() }
    }

    Write-Output (Get-Item -LiteralPath $FullPath -ErrorAction Stop)
}
