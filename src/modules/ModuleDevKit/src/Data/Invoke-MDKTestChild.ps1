param(
    [Parameter(Mandatory)]
    [string] $InputPath
)

$ErrorActionPreference = 'Stop'

try {
    $ModuleRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $ModuleDirectory = Split-Path -Parent $ModuleRoot
    $ModulePaths = @($env:PSModulePath -split [IO.Path]::PathSeparator)
    foreach ($Path in @((Join-Path $PSHOME 'Modules'), $ModuleDirectory)) {
        if ($Path -notin $ModulePaths) {
            $ModulePaths = @($Path) + $ModulePaths
        }
    }

    $env:PSModulePath = $ModulePaths -join [IO.Path]::PathSeparator

    . (Join-Path $ModuleRoot 'src\Private\Initialize-UserModulePath.ps1')
    Initialize-UserModulePath

    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Utility\Microsoft.PowerShell.Utility.psd1') `
        -ErrorAction Stop

    $InputData = [IO.File]::ReadAllText($InputPath, [Text.Encoding]::UTF8) |
        Microsoft.PowerShell.Utility\ConvertFrom-Json

    $ModulePaths = @($env:PSModulePath -split [IO.Path]::PathSeparator)

    foreach ($Path in @($InputData.ModulePath -split [IO.Path]::PathSeparator)) {
        if (-not [string]::IsNullOrWhiteSpace($Path) -and $Path -notin $ModulePaths) {
            $ModulePaths += $Path
        }
    }

    $env:PSModulePath = $ModulePaths -join [IO.Path]::PathSeparator

    Import-Module -Name $InputData.ModuleManifest -Force -ErrorAction Stop

    $Parameters = @{}
    foreach ($Property in $InputData.Parameters.PSObject.Properties) {
        $Parameters[$Property.Name] = $Property.Value
    }

    Invoke-MDKTest @Parameters
} catch {
    [Console]::Error.WriteLine($_.ToString())
    exit 1
}
