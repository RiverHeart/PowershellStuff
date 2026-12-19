BeforeAll {
    $ModuleManifest = Join-Path $PSScriptRoot '..\ModuleDevKit.psd1'
    Import-Module $ModuleManifest -Force -ErrorAction Stop
}

Describe 'Install-MDKBootstrap' {
    It 'resolves both Windows user module locations' {
        $Paths = @(InModuleScope ModuleDevKit { Get-MDKBootstrapInstallPaths })

        if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
            $DocumentsPath = [Environment]::GetFolderPath('MyDocuments')
            $ExpectedPaths = @(
                (Join-Path $DocumentsPath 'WindowsPowerShell\Modules\MDKBootstrap')
                (Join-Path $DocumentsPath 'PowerShell\Modules\MDKBootstrap')
            )
        } else {
            $ExpectedPaths = @(
                (Join-Path $HOME '.local/share/powershell/Modules/MDKBootstrap')
            )
        }

        $Paths | Should -Be $ExpectedPaths
    }

    It 'installs a valid script module in each destination' {
        $InstallPaths = @(
            (Join-Path $TestDrive 'WindowsPowerShell\Modules\MDKBootstrap')
            (Join-Path $TestDrive 'PowerShell\Modules\MDKBootstrap')
        )

        InModuleScope ModuleDevKit -Parameters @{ Paths = $InstallPaths } {
            param($Paths)

            $script:MDKBootstrapTestPaths = $Paths
            Mock Get-MDKBootstrapInstallPaths { $script:MDKBootstrapTestPaths }

            $InstalledPaths = @(Install-MDKBootstrap -Confirm:$false)
            $InstalledPaths | Should -Be $Paths

            foreach ($InstalledPath in $Paths) {
                $ManifestPath = Join-Path $InstalledPath 'MDKBootstrap.psd1'
                $ModulePath = Join-Path $InstalledPath 'MDKBootstrap.psm1'

                (Test-Path -LiteralPath $ManifestPath -PathType Leaf) | Should -BeTrue
                (Test-Path -LiteralPath $ModulePath -PathType Leaf) | Should -BeTrue
                (Test-ModuleManifest -Path $ManifestPath -ErrorAction Stop).Name |
                    Should -Be 'MDKBootstrap'
            }

            Import-Module (Join-Path $Paths[0] 'MDKBootstrap.psd1') -Force -ErrorAction Stop
            (Get-Command Init-LocalDev -Module MDKBootstrap -ErrorAction Stop).Name |
                Should -Be 'Init-LocalDev'
            Remove-Module MDKBootstrap -Force
        }
    }

    It 'refuses to overwrite an existing module unless Force is specified' {
        $InstallPaths = @(
            (Join-Path $TestDrive 'Existing\WindowsPowerShell\Modules\MDKBootstrap')
            (Join-Path $TestDrive 'Existing\PowerShell\Modules\MDKBootstrap')
        )
        $null = New-Item -Path $InstallPaths[0] -ItemType Directory -Force
        $ExistingFile = Join-Path $InstallPaths[0] 'custom.txt'
        Set-Content -LiteralPath $ExistingFile -Value 'preserve'

        InModuleScope ModuleDevKit -Parameters @{ Paths = $InstallPaths } {
            param($Paths)

            $script:MDKBootstrapTestPaths = $Paths
            Mock Get-MDKBootstrapInstallPaths { $script:MDKBootstrapTestPaths }

            { Install-MDKBootstrap -Confirm:$false } |
                Should -Throw '*Use -Force to replace*'

            (Test-Path -LiteralPath $Paths[1]) | Should -BeFalse
            Get-Content -LiteralPath (Join-Path $Paths[0] 'custom.txt') |
                Should -Be 'preserve'
        }
    }

    It 'replaces generated files with Force while preserving other files' {
        $InstallPath = Join-Path $TestDrive 'Force\MDKBootstrap'
        $null = New-Item -Path $InstallPath -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path $InstallPath 'MDKBootstrap.psm1') -Value 'old'
        Set-Content -LiteralPath (Join-Path $InstallPath 'custom.txt') -Value 'keep'

        InModuleScope ModuleDevKit -Parameters @{ Path = $InstallPath } {
            param($Path)
            $script:MDKBootstrapTestPath = $Path
            Mock Get-MDKBootstrapInstallPaths { $script:MDKBootstrapTestPath }
            Install-MDKBootstrap -Force -Confirm:$false | Should -Be $Path
        }
        Get-Content -LiteralPath (Join-Path $InstallPath 'custom.txt') | Should -Be 'keep'
        (Get-Content -LiteralPath (Join-Path $InstallPath 'MDKBootstrap.psm1') -Raw) |
            Should -Match 'function Initialize-LocalDev'
    }

    It 'honors WhatIf without writing files' {
        $InstallPath = Join-Path $TestDrive 'WhatIf\MDKBootstrap'
        InModuleScope ModuleDevKit -Parameters @{ Path = $InstallPath } {
            param($Path)
            $script:MDKBootstrapTestPath = $Path
            Mock Get-MDKBootstrapInstallPaths { $script:MDKBootstrapTestPath }
            Install-MDKBootstrap -WhatIf
        }
        Test-Path -LiteralPath $InstallPath | Should -BeFalse
    }

    It 'autoloads the installed bootstrap before running a repository test in a clean process' {
        $ModuleRoot = Join-Path $TestDrive 'AutoLoad\Modules'
        $InstallPath = Join-Path $ModuleRoot 'MDKBootstrap'
        $RepositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
        $RepositoryModules = Join-Path $RepositoryRoot 'src\modules'

        InModuleScope ModuleDevKit -Parameters @{ Path = $InstallPath } {
            param($Path)
            $script:MDKBootstrapTestPath = $Path
            Mock Get-MDKBootstrapInstallPaths { $script:MDKBootstrapTestPath }
            $null = Install-MDKBootstrap -Confirm:$false
        }

        $OriginalModulePath = $env:PSModulePath
        $OriginalExtra = $env:PSModulePathExtra
        try {
            $env:PSModulePath = @(
                $ModuleRoot
                $OriginalModulePath -split [regex]::Escape([IO.Path]::PathSeparator) |
                    Where-Object { $_ -and $_ -ne $RepositoryModules }
            ) -join [IO.Path]::PathSeparator
            $env:PSModulePathExtra = $RepositoryModules
            $PowerShell = (Get-Process -Id $PID).Path
            $Command = @'
$ErrorActionPreference = 'Stop'
Init-LocalDev
Invoke-MDKTest -Project TabCentral -Path 'Tests\Assert-Property.tests.ps1' -ExitOnError
if ((Get-Module ModuleDevKit).ModuleBase -ne (Join-Path $env:PSModulePathExtra 'ModuleDevKit')) {
    throw 'ModuleDevKit was not loaded from the configured development path.'
}
'@
            $Output = @(& $PowerShell -NoProfile -NonInteractive -Command $Command 2>&1)
            $LASTEXITCODE | Should -Be 0 -Because ($Output | Out-String)
            ($Output | Out-String) | Should -Match 'Tests Passed: \d+, Failed: 0'
        } finally {
            $env:PSModulePath = $OriginalModulePath
            $env:PSModulePathExtra = $OriginalExtra
        }
    }
}

Describe 'Init-LocalDev' {
    BeforeAll {
        $BootstrapManifest = Join-Path $PSScriptRoot '..\src\Data\Templates\MDKBootstrap\MDKBootstrap.psd1'
        Import-Module $BootstrapManifest -Force -ErrorAction Stop
    }
    BeforeEach {
        $OriginalModulePath = $env:PSModulePath
        $OriginalExtra = $env:PSModulePathExtra
    }
    AfterEach {
        $env:PSModulePath = $OriginalModulePath
        $env:PSModulePathExtra = $OriginalExtra
    }
    AfterAll {
        Remove-Module MDKBootstrap -Force -ErrorAction SilentlyContinue
    }

    It 'prepends multiple paths in order, moving existing entries and remaining idempotent' {
        $Separator = [IO.Path]::PathSeparator
        $First = Join-Path $TestDrive 'first'
        $Second = Join-Path $TestDrive 'second'
        $Existing = Join-Path $TestDrive 'installed'
        $env:PSModulePathExtra = @($First, $Second, $First) -join $Separator
        $env:PSModulePath = @($Existing, $Second) -join $Separator

        Init-LocalDev
        $env:PSModulePath | Should -Be (@($First, $Second, $Existing) -join $Separator)
        Init-LocalDev
        $env:PSModulePath | Should -Be (@($First, $Second, $Existing) -join $Separator)
    }

    It 'reports an unset or empty extra path without changing PSModulePath' {
        $env:PSModulePathExtra = $null
        { Init-LocalDev } | Should -Throw '*PSModulePathExtra is not set*'
        $env:PSModulePath | Should -Be $OriginalModulePath

        $env:PSModulePathExtra = [string] [IO.Path]::PathSeparator
        { Init-LocalDev } | Should -Throw '*does not contain any module directories*'
        $env:PSModulePath | Should -Be $OriginalModulePath
    }
}
