<#
.SYNOPSIS
    Starts a WPF application entry point inside an application module's scope.

.DESCRIPTION
    Imports an application module and dot-sources an entry point in that module's
    session state. The entry point can therefore call functions that the application
    module does not export. The entry point defaults to the manifest's
    PrivateData.Application.EntryPoint when it is not supplied explicitly.

.PARAMETER Name
    Name of an available module tagged WPFApplication.

.PARAMETER ModulePath
    Path to the application module manifest or script module.

.PARAMETER EntryPoint
    Path to the application entry point, relative to the application module root.
    Overrides the entry point specified in the module's manifest.

.PARAMETER Force
    Forces the application module to reload before running the entry point.

.EXAMPLE
    Start an application from its module manifest and explicit entry point.

    Start-WPFApplication -ModulePath ./MyApp.psd1 -EntryPoint src/Views/main.gui.ps1 -Force

.EXAMPLE
    Start a discoverable application using its manifest entry point.

    Start-WPFApplication -Name MyApp
#>
function Start-WPFApplication {
    [CmdletBinding(DefaultParameterSetName = 'ByPath')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'ByName')]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory, ParameterSetName = 'ByPath')]
        [ValidateNotNullOrEmpty()]
        [string] $ModulePath,

        [ValidateNotNullOrEmpty()]
        [string] $EntryPoint,

        [switch] $Force
    )

    if ($PSCmdlet.ParameterSetName -eq 'ByName') {
        $AvailableApplication = Get-WPFApplication -Name $Name | Select-Object -First 1
        if ($null -eq $AvailableApplication) {
            throw "Application module '$Name' was not found."
        }
        $ModulePath = $AvailableApplication.Path
    }

    $ResolvedModulePath = Resolve-Path -LiteralPath $ModulePath -ErrorAction Stop
    $ApplicationModules = @(
        Import-Module -Name $ResolvedModulePath.ProviderPath -PassThru -Force:$Force -ErrorAction Stop
    )

    if ($ApplicationModules.Count -ne 1) {
        throw "Application module '$ModulePath' resolved to $($ApplicationModules.Count) modules; expected exactly one."
    }

    $ApplicationModule = $ApplicationModules[0]
    if (-not $PSBoundParameters.ContainsKey('EntryPoint')) {
        $ApplicationData = $ApplicationModule.PrivateData.Application
        $ManifestEntryPoint = if ($null -ne $ApplicationData) { $ApplicationData.EntryPoint }
        if ([string]::IsNullOrWhiteSpace($ManifestEntryPoint)) {
            throw "Application module '$ModulePath' does not specify an entry point."
        }
        $EntryPoint = $ManifestEntryPoint
    }

    if ([System.IO.Path]::IsPathRooted($EntryPoint)) {
        throw "Entry point '$EntryPoint' must be relative to the application module root."
    }

    $ModuleRoot = [System.IO.Path]::GetFullPath($ApplicationModule.ModuleBase).TrimEnd('\', '/')
    $CandidateEntryPoint = [System.IO.Path]::GetFullPath((Join-Path $ModuleRoot $EntryPoint))

    if (-not (Test-Path -LiteralPath $CandidateEntryPoint -PathType Leaf)) {
        throw "Application entry point '$CandidateEntryPoint' was not found."
    }

    $ResolvedEntryPoint = (Resolve-Path -LiteralPath $CandidateEntryPoint -ErrorAction Stop).ProviderPath
    $ModuleRootPrefix = $ModuleRoot + [System.IO.Path]::DirectorySeparatorChar
    if (-not $ResolvedEntryPoint.StartsWith($ModuleRootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Application entry point '$ResolvedEntryPoint' is outside module root '$ModuleRoot'."
    }

    & $ApplicationModule {
        param($Path)

        . $Path
    } $ResolvedEntryPoint
}
