using namespace System.IO
using namespace System.Management.Automation
using namespace System.Management.Automation.Runspaces
using namespace System.Text

<#
.SYNOPSIS
    Writes a JSON snapshot of a module's command metadata.

.DESCRIPTION
    Discovers exported cmdlets and functions and reads their parameter metadata
    in a separate runspace, then writes data-only snapshots to a JSON array.
    Dynamic parameters are not included. Discovery can import trusted modules
    and execute their initialization or dynamic metadata code in the runspace.

.PARAMETER Name
    The exact name or filesystem path of the module, or the core snap-in name.
    Relative module paths resolve from the caller's PowerShell location.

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

    New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path .\Core.json
#>
function New-NitpickModuleStub {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ArgumentCompleter({ Complete-NitpickModule @args })]
        [string] $Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [switch] $Force
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name) -or
            [WildcardPattern]::ContainsWildcardCharacters($Name)
        ) {
            throw 'Name must be a non-empty, exact module name.'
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

        if (-not (Should-Process $FullPath "Write command metadata for '$Name'")) {
            return
        }

        $ModuleName = $Name
        if ($Name -match '[\\/:]') {
            $ModuleProvider = $null
            $ModuleDrive = $null
            $ModuleName = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
                $Name, [ref] $ModuleProvider, [ref] $ModuleDrive
            )

            if ($ModuleProvider.Name -ne 'FileSystem') {
                throw 'Module paths must use the FileSystem provider.'
            }
        }

        $HelperPath = Join-Path $script:ModuleRoot 'Private\ModuleStubbing\Get-NitpickModuleMetadata.ps1'
        $InitialState = [InitialSessionState]::CreateDefault2()
        $PowerShell = [PowerShell]::Create($InitialState)

        try {
            # Retrieve module metadata from an isolated PowerShell runspace
            # to avoid polluting the current session
            [void] $PowerShell.AddScript({
                param($MetadataHelper, $TargetModule)

                $ErrorActionPreference = 'Stop'
                . $MetadataHelper
                Get-NitpickModuleMetadata -Name $TargetModule
            }).AddArgument($HelperPath).AddArgument($ModuleName)

            $Data = @($PowerShell.Invoke())

            if ($PowerShell.HadErrors) {
                $Messages = @(
                    $PowerShell.Streams.Error | ForEach-Object { $_.ToString() }
                ) -join '; '

                throw "Failed to discover commands for '$Name': $Messages"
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
}
