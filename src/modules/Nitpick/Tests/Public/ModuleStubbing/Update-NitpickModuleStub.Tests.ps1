BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1') -Force -ErrorAction Stop
    . (Join-Path $PSScriptRoot '..\..\Support\ModuleStubCacheFixtures.ps1')
}

Describe 'Update-NitpickModuleStub' {
    It 'creates and refreshes a usable cached stub for the current host' {
        $Cache = Join-Path $TestDrive 'refresh'
        $File = Update-NitpickModuleStub -Name Microsoft.PowerShell.Core -CacheDirectory $Cache
        $File.DirectoryName | Should -Be $Cache
        $Suffix = "_$($PSVersionTable.PSEdition)_$($PSVersionTable.PSVersion).json"
        $File.Name | Should -Match ([regex]::Escape($Suffix) + '$')

        [System.IO.File]::WriteAllText($File.FullName, 'old data')
        $Updated = Update-NitpickModuleStub -Name microsoft.powershell.core -CacheDirectory $Cache
        $Updated.FullName | Should -Be $File.FullName
        $Records = @(Get-Content -LiteralPath $Updated.FullName -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        @($Records | Where-Object Name -eq 'Get-Command') | Should -HaveCount 1
        @(Get-ChildItem -LiteralPath $Cache -Filter '*.json' -Force) | Should -HaveCount 1
        Test-Path -LiteralPath "$($Updated.FullName).lock" | Should -BeTrue

        $Config = @{ Rules = @{ 'Nitpick/InvalidCommandInvocation' = @{ StubPath = $Updated.FullName } } }
        @(Start-Nitpicking -Script 'Test-ModuleManifest' -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation -Output Object -NoSummary) | Should -HaveCount 1
    }

    It 'keeps separate cache files for different module versions' {
        $ModuleName = 'NitpickCacheVersionFixture'
        $ModuleDirectory = Join-Path $TestDrive $ModuleName
        $null = New-Item -ItemType Directory -Path $ModuleDirectory
        'function Get-CacheFixture { param([string] $Name) }; Export-ModuleMember -Function Get-CacheFixture' |
            Set-Content -LiteralPath (Join-Path $ModuleDirectory "$ModuleName.psm1") -Encoding UTF8
        $Manifest = Join-Path $ModuleDirectory "$ModuleName.psd1"
        $OriginalModulePath = $env:PSModulePath
        try {
            $env:PSModulePath = $TestDrive + [System.IO.Path]::PathSeparator + $OriginalModulePath
            $Cache = Join-Path $TestDrive 'versions'
            "@{ RootModule = '$ModuleName.psm1'; ModuleVersion = '1.0.0' }" |
                Set-Content -LiteralPath $Manifest -Encoding UTF8

            $First = Update-NitpickModuleStub -Name $ModuleName -CacheDirectory $Cache
            "@{ RootModule = '$ModuleName.psm1'; ModuleVersion = '2.0.0' }" |
                Set-Content -LiteralPath $Manifest -Encoding UTF8

            $Second = Update-NitpickModuleStub -Name $ModuleName -CacheDirectory $Cache
            $First.FullName | Should -Not -Be $Second.FullName
            Test-Path -LiteralPath $First.FullName | Should -BeTrue
            Test-Path -LiteralPath $Second.FullName | Should -BeTrue
            $Json = [System.IO.File]::ReadAllText($First.FullName)
            $Json.TrimStart().StartsWith('[') | Should -BeTrue
            @(ConvertFrom-Json -InputObject $Json | ForEach-Object { $_ }) | Should -HaveCount 1
            (Get-NitpickModuleStub -Name $ModuleName -Version '1.0.0' -CacheDirectory $Cache).FullName |
                Should -Be $First.FullName
            (Get-NitpickModuleStub -Name $ModuleName -Version '2.0.0' -CacheDirectory $Cache).FullName |
                Should -Be $Second.FullName
        } finally {
            $env:PSModulePath = $OriginalModulePath
        }
    }

    It 'preserves the previous file and cleans up when generation fails' {
        $Cache = Join-Path $TestDrive 'failure'
        $File = New-TestModuleStubCache -CacheDirectory $Cache
        $Original = [System.IO.File]::ReadAllText($File.FullName)
        Mock New-NitpickModuleStub -ModuleName Nitpick {
            param($Path)
            [System.IO.File]::WriteAllText($Path, 'incomplete')
            throw 'Stub generation failed'
        }

        { Update-NitpickModuleStub -Name NitpickCacheFixture -CacheDirectory $Cache } |
            Should -Throw '*Stub generation failed*'
        [System.IO.File]::ReadAllText($File.FullName) | Should -BeExactly $Original
        @(Get-ChildItem -LiteralPath $Cache -Filter '*.json' -Force) | Should -HaveCount 1
        @(Get-ChildItem -LiteralPath $Cache -Filter '.nitpick-*' -Force) | Should -HaveCount 0
    }

    It 'rejects malformed generated data without replacing the cache' {
        $Cache = Join-Path $TestDrive 'invalid'
        $File = New-TestModuleStubCache -CacheDirectory $Cache
        $Original = [System.IO.File]::ReadAllText($File.FullName)
        Mock New-NitpickModuleStub -ModuleName Nitpick {
            param($Path)
            [System.IO.File]::WriteAllText($Path, '[{"Name":"Incomplete"}]')
        }

        { Update-NitpickModuleStub -Name NitpickCacheFixture -CacheDirectory $Cache } |
            Should -Throw '*Invalid command metadata stub*'
        [System.IO.File]::ReadAllText($File.FullName) | Should -BeExactly $Original
        @(Get-ChildItem -LiteralPath $Cache -Filter '*.json' -Force) | Should -HaveCount 1
        @(Get-ChildItem -LiteralPath $Cache -Filter '.nitpick-*' -Force) | Should -HaveCount 0
    }

    It 'preserves the cache when another writer holds the item lock' {
        $Cache = Join-Path $TestDrive 'locked'
        $File = New-TestModuleStubCache -CacheDirectory $Cache
        $Original = [System.IO.File]::ReadAllText($File.FullName)

        Mock New-NitpickModuleStub -ModuleName Nitpick {
            param($Path)
            [System.IO.File]::WriteAllText($Path, ($Original -replace 'Get-CacheFixture', 'Get-ReplacementFixture'))
        }

        $Lock = [System.IO.File]::Open("$($File.FullName).lock", 'CreateNew', 'ReadWrite', 'None')

        try {
            { Update-NitpickModuleStub -Name NitpickCacheFixture -CacheDirectory $Cache } |
                Should -Throw '*currently being written*'
            [System.IO.File]::ReadAllText($File.FullName) | Should -BeExactly $Original
        } finally {
            $Lock.Dispose()
        }
    }

    It 'does not create the cache or discover a module under WhatIf' {
        $Cache = Join-Path $TestDrive 'whatif'
        $PreviousQuietWhatIf = $env:WHATIF__QUIET
        try {
            $env:WHATIF__QUIET = $true
            Update-NitpickModuleStub -Name MissingNitpickModule -CacheDirectory $Cache -WhatIf
            Test-Path -LiteralPath $Cache | Should -BeFalse
        } finally {
            $env:WHATIF__QUIET = $PreviousQuietWhatIf
        }
    }
}
