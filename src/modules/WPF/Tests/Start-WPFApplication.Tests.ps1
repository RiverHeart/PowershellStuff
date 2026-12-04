Describe 'Start-WPFApplication' -Tag 'Start-WPFApplication' {
    BeforeDiscovery {
        Import-Module -Name "$PSScriptRoot/../WPF.psd1" -Force
    }

    BeforeAll {
        $script:ApplicationRoot = Join-Path $TestDrive 'TestApplication'
        $script:ViewRoot = Join-Path $script:ApplicationRoot 'src/Views'
        $script:ModulePath = Join-Path $script:ApplicationRoot 'TestApplication.psd1'
        $script:EntryPoint = 'src/Views/main.gui.ps1'

        $null = New-Item -Path $script:ViewRoot -ItemType Directory -Force

        @'
function Invoke-PrivateApplicationCommand {
    'private application command reached'
}

Export-ModuleMember -Function @()
'@ | Set-Content -Path (Join-Path $script:ApplicationRoot 'TestApplication.psm1') -Encoding UTF8

        @'
@{
    RootModule = 'TestApplication.psm1'
    ModuleVersion = '1.0.0'
    FunctionsToExport = @()
    PrivateData = @{
        Application = @{ EntryPoint = 'src/Views/main.gui.ps1' }
        PSData = @{ Tags = @('WPFApplication') }
    }
}
'@ | Set-Content -Path $script:ModulePath -Encoding UTF8

        'Invoke-PrivateApplicationCommand' |
            Set-Content -Path (Join-Path $script:ApplicationRoot $script:EntryPoint) -Encoding UTF8
        "'explicit override'" |
            Set-Content -Path (Join-Path $script:ViewRoot 'override.gui.ps1') -Encoding UTF8
    }

    It 'Runs the entry point in application module scope' {
        $Result = Start-WPFApplication `
            -ModulePath $script:ModulePath `
            -EntryPoint $script:EntryPoint `
            -Force

        $Result | Should -Be 'private application command reached'
    }

    It 'Uses the manifest entry point when none is supplied' {
        Start-WPFApplication -ModulePath $script:ModulePath -Force |
            Should -Be 'private application command reached'
    }

    It 'Uses an explicit entry point instead of the manifest entry point' {
        Start-WPFApplication -ModulePath $script:ModulePath -EntryPoint 'src/Views/override.gui.ps1' -Force |
            Should -Be 'explicit override'
    }

    It 'Discovers and starts a tagged application by name' {
        $PreviousModulePath = $env:PSModulePath
        try {
            $env:PSModulePath = $TestDrive + [IO.Path]::PathSeparator + $PreviousModulePath
            $Applications = @(Get-WPFApplication -Name 'TestApplication')
            $Applications.Count | Should -Be 1
            $Applications[0].Path | Should -Be $script:ModulePath
            Start-WPFApplication -Name 'TestApplication' -Force |
                Should -Be 'private application command reached'
        } finally {
            $env:PSModulePath = $PreviousModulePath
        }
    }

    It 'Reports an unknown application name' {
        { Start-WPFApplication -Name 'WPFApplicationThatDoesNotExist' } |
            Should -Throw '*was not found*'
    }

    It 'Does not discover or start an untagged module by name' {
        $ModuleDirectory = Join-Path $TestDrive 'PlainModule'
        $null = New-Item -Path $ModuleDirectory -ItemType Directory -Force
        "'plain module'" | Set-Content -Path (Join-Path $ModuleDirectory 'PlainModule.psm1') -Encoding UTF8
        New-ModuleManifest -Path (Join-Path $ModuleDirectory 'PlainModule.psd1') `
            -RootModule 'PlainModule.psm1' -ModuleVersion '1.0.0'

        $PreviousModulePath = $env:PSModulePath
        try {
            $env:PSModulePath = $TestDrive + [IO.Path]::PathSeparator + $PreviousModulePath
            @(Get-WPFApplication -Name 'PlainModule').Count | Should -Be 0
            { Start-WPFApplication -Name 'PlainModule' } | Should -Throw '*was not found*'
        } finally {
            $env:PSModulePath = $PreviousModulePath
        }
    }

    It 'Reports missing entry point metadata' {
        $ModulePathWithoutMetadata = Join-Path $script:ApplicationRoot 'NoEntryPoint.psd1'
        New-ModuleManifest -Path $ModulePathWithoutMetadata -RootModule 'TestApplication.psm1' `
            -ModuleVersion '1.0.0' -FunctionsToExport @()

        { Start-WPFApplication -ModulePath $ModulePathWithoutMetadata -Force } |
            Should -Throw '*does not specify an entry point*'
    }

    It 'Rejects an entry point outside the module root when specified in metadata' {
        $OutsideEntryPoint = Join-Path $TestDrive 'metadata-outside.ps1'
        "'outside'" | Set-Content -Path $OutsideEntryPoint -Encoding UTF8
        $InvalidManifest = Join-Path $script:ApplicationRoot 'InvalidEntryPoint.psd1'
        @'
@{
    RootModule = 'TestApplication.psm1'
    ModuleVersion = '1.0.0'
    FunctionsToExport = @()
    PrivateData = @{ Application = @{ EntryPoint = '../metadata-outside.ps1' } }
}
'@ | Set-Content -Path $InvalidManifest -Encoding UTF8

        { Start-WPFApplication -ModulePath $InvalidManifest -Force } |
            Should -Throw '*outside module root*'
    }

    It 'Rejects an entry point outside the application module root' {
        $OutsideEntryPoint = Join-Path $TestDrive 'outside.ps1'
        "'outside'" | Set-Content -Path $OutsideEntryPoint -Encoding UTF8

        {
            Start-WPFApplication `
                -ModulePath $script:ModulePath `
                -EntryPoint '../outside.ps1' `
                -Force
        } | Should -Throw '*outside module root*'
    }

    It 'Reports a missing entry point' {
        {
            Start-WPFApplication `
                -ModulePath $script:ModulePath `
                -EntryPoint 'src/Views/missing.gui.ps1' `
                -Force
        } | Should -Throw '*was not found*'
    }
}
