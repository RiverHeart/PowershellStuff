BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1') -Force -ErrorAction Stop
    . (Join-Path $PSScriptRoot '..\..\Support\ModuleStubCacheFixtures.ps1')
    $script:Cache = Join-Path $TestDrive 'lookup'
    $script:File = New-TestModuleStubCache -CacheDirectory $script:Cache
    $script:Original = [System.IO.File]::ReadAllText($script:File.FullName)
    $script:Records = @(ConvertFrom-Json -InputObject $script:Original | ForEach-Object { $_ })
    $script:Version = [version] $script:Records[0].ModuleVersion
}

Describe 'Get-NitpickModuleStub' {
    It 'finds a validated cache by case-insensitive name and exact version' {
        $Found = Get-NitpickModuleStub `
            -Name nitpickcachefixture `
            -Version $script:Version `
            -CacheDirectory $script:Cache

        $Found.FullName | Should -Be $script:File.FullName

        (Get-NitpickModuleStub `
            -Name NitpickCacheFixture `
            -CacheDirectory $script:Cache
        ).FullName |
            Should -Be $script:File.FullName
    }

    It 'does not discover modules or create a missing cache' {
        $Missing = Join-Path $TestDrive 'absent'
        Mock New-NitpickModuleStub -ModuleName Nitpick { throw 'Discovery called' }
        Mock Get-Module -ModuleName Nitpick { throw 'Discovery called' }

        { Get-NitpickModuleStub -Name Missing -CacheDirectory $Missing } |
            Should -Throw '*Update-NitpickModuleStub*'

        Test-Path -LiteralPath $Missing | Should -BeFalse
    }

    It 'ignores cache files from other host versions and editions' {
        $OtherHost = Join-Path $script:Cache 'nitpickcachefixture_1.2.3_Other_1.0.json'
        [System.IO.File]::WriteAllText($OtherHost, 'bad')

        try {
            (Get-NitpickModuleStub `
                -Name NitpickCacheFixture `
                -CacheDirectory $script:Cache
            ).FullName |
                Should -Be $script:File.FullName
        } finally {
            Remove-Item -LiteralPath $OtherHost -Force
        }
    }

    It 'requires a version when multiple versions match and ignores other hosts' {
        $OtherVersion = '2.3.4'
        $Name = 'nitpickcachefixture_{0}_{1}_{2}.json' -f $OtherVersion,
            $PSVersionTable.PSEdition, $PSVersionTable.PSVersion

        $Other = Join-Path $script:Cache $Name
        $Copy = @(ConvertFrom-Json -InputObject $script:Original | ForEach-Object { $_ })

        foreach ($Record in $Copy) { $Record.ModuleVersion = $OtherVersion }

        [System.IO.File]::WriteAllText($Other, (ConvertTo-Json -InputObject $Copy -Depth 10))

        try {
            { Get-NitpickModuleStub `
                -Name NitpickCacheFixture `
                -CacheDirectory $script:Cache
            } |
                Should -Throw '*Multiple*Version*'

            (Get-NitpickModuleStub `
                -Name NitpickCacheFixture `
                -Version $OtherVersion `
                -CacheDirectory $script:Cache
            ).FullName |
                Should -Be $Other

            { Get-NitpickModuleStub `
                -Name NitpickCacheFixture `
                -Version '99.99' `
                -CacheDirectory $script:Cache
            } |
                Should -Throw '*No cached stub*'
        } finally {
            Remove-Item -LiteralPath $Other -Force
        }
    }

    It 'rejects malformed or mismatched cached records with refresh guidance' {
        try {
            [System.IO.File]::WriteAllText($script:File.FullName, 'bad')
            { Get-NitpickModuleStub `
                -Name NitpickCacheFixture `
                -CacheDirectory $script:Cache `
            } |
                Should -Throw '*invalid*Update-NitpickModuleStub*'

            $Copy = @(ConvertFrom-Json -InputObject $script:Original | ForEach-Object { $_ })
            $Copy[0].ModuleVersion = '99.99'

            [System.IO.File]::WriteAllText(
                $script:File.FullName,
                (ConvertTo-Json -InputObject $Copy -Depth 10)
            )

            { Get-NitpickModuleStub `
                -Name NitpickCacheFixture `
                -CacheDirectory $script:Cache `
            } |
                Should -Throw '*does not match*'

            $Copy[0].ModuleVersion = [string] $script:Version
            $Copy[0].ModuleName = 'Other'

            [System.IO.File]::WriteAllText($script:File.FullName, (ConvertTo-Json -InputObject $Copy -Depth 10))

            { Get-NitpickModuleStub `
                -Name NitpickCacheFixture `
                -CacheDirectory $script:Cache `
            } |
                Should -Throw '*does not match*'
        } finally {
            [System.IO.File]::WriteAllText($script:File.FullName, $script:Original)
        }
    }
}
