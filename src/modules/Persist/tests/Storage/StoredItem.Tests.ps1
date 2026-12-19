Describe 'Persist storage' -Tag 'Storage' {
    BeforeDiscovery {
        $ModulePath = Join-Path $PSScriptRoot '..\..\Persist.psd1'
        Import-Module -Name $ModulePath -Force
    }

    BeforeEach {
        $Storage = New-StorageContext `
            -Name 'StorageTests' `
            -Publisher 'TestPublisher' `
            -RootPath $TestDrive
    }

    It 'exports the storage commands' {
        $Commands = Get-Command `
            New-StorageContext,
            Get-StoredItem,
            Set-StoredItem,
            Remove-StoredItem

        $Commands.ModuleName | Should -Be @('Persist', 'Persist', 'Persist', 'Persist')
    }

    It 'creates a storage context for a named consumer' {
        $Storage.PSObject.TypeNames | Should -Contain 'Persist.StorageContext'
        $Storage.Name | Should -Be 'StorageTests'
        $Storage.RootPath | Should -Be (Join-Path $TestDrive 'TestPublisher\StorageTests')
        Test-Path -LiteralPath $Storage.RootPath -PathType Container | Should -BeTrue
    }

    It 'uses Persist as the default publisher' {
        $DefaultStorage = New-StorageContext -Name 'DefaultPublisher' -RootPath $TestDrive

        $DefaultStorage.Publisher | Should -Be 'Persist'
        $DefaultStorage.RootPath | Should -Be (Join-Path $TestDrive 'Persist\DefaultPublisher')
    }

    It 'creates a context at an exact filesystem path' {
        $Path = Join-Path $TestDrive 'Exact [storage]'
        $Exact = New-StorageContext -Path $Path
        $Exact.RootPath | Should -Be $Path
        Set-StoredItem -Storage $Exact -Name 'Item' -Value 'value'
        Get-StoredItem -Storage $Exact -Name 'Item' | Should -Be 'value'
        Test-Path -LiteralPath (Join-Path $Path 'Item.json') | Should -BeTrue
    }

    It 'rejects non-filesystem storage paths' {
        { New-StorageContext -Path 'Variable:\example' } | Should -Throw '*FileSystem*'
    }

    It 'resolves a relative exact path from the PowerShell location' {
        Push-Location $TestDrive
        try {
            $Exact = New-StorageContext -Path '.\relative'
            $Exact.RootPath | Should -Be (Join-Path $TestDrive 'relative')
        } finally {
            Pop-Location
        }
    }

    It 'round-trips a CLIXML snapshot' {
        $Value = [pscustomobject] @{
            Name = 'Bulbasaur'
            Id   = 1
        }

        Set-StoredItem -Storage $Storage -Name 'Pokemon' -Value $Value -Format CliXml
        $Actual = Get-StoredItem -Storage $Storage -Name 'Pokemon' -Format CliXml

        $Actual.Name | Should -Be 'Bulbasaur'
        $Actual.Id | Should -Be 1
        Join-Path $Storage.RootPath 'Pokemon.clixml' | Should -Exist
    }

    It 'round-trips a JSON document by default' {
        $Value = @(
            [pscustomobject] @{
                Name = 'Bulbasaur'
                Id   = 1
            }
        )

        Set-StoredItem -Storage $Storage -Name 'Pokemon' -Value $Value
        $Actual = @(Get-StoredItem -Storage $Storage -Name 'Pokemon')

        $Actual.Count | Should -Be 1
        $Actual[0].Name | Should -Be 'Bulbasaur'
        $Actual[0].Id | Should -Be 1
        Join-Path $Storage.RootPath 'Pokemon.json' | Should -Exist
    }

    It 'replaces an existing item' {
        Set-StoredItem -Storage $Storage -Name 'Pokemon' -Value 'Bulbasaur'
        Set-StoredItem -Storage $Storage -Name 'Pokemon' -Value 'Ivysaur'

        Get-StoredItem -Storage $Storage -Name 'Pokemon' | Should -Be 'Ivysaur'
    }

    It 'returns no output for a missing item' {
        Get-StoredItem -Storage $Storage -Name 'Missing' | Should -BeNullOrEmpty
    }

    It 'removes an existing item' {
        Set-StoredItem -Storage $Storage -Name 'Pokemon' -Value 'Bulbasaur'

        Remove-StoredItem -Storage $Storage -Name 'Pokemon'

        Get-StoredItem -Storage $Storage -Name 'Pokemon' | Should -BeNullOrEmpty
    }

    It 'removes a CLIXML item' {
        Set-StoredItem -Storage $Storage -Name 'Pokemon' -Value 'Bulbasaur' -Format CliXml

        Remove-StoredItem -Storage $Storage -Name 'Pokemon' -Format CliXml

        Get-StoredItem -Storage $Storage -Name 'Pokemon' -Format CliXml | Should -BeNullOrEmpty
    }

    It 'rejects item names that can escape the storage directory' {
        {
            Set-StoredItem -Storage $Storage -Name '..\Pokemon' -Value 'Bulbasaur'
        } | Should -Throw '*not a valid file name*'
    }

    It 'reports corrupt stored data instead of treating it as missing' {
        Set-Content -LiteralPath (Join-Path $Storage.RootPath 'Pokemon.json') -Value 'not json'

        {
            Get-StoredItem -Storage $Storage -Name 'Pokemon'
        } | Should -Throw
    }

    It 'rejects a concurrent write to the same item' {
        $LockPath = Join-Path $Storage.RootPath 'Pokemon.json.lock'
        $LockStream = [System.IO.File]::Open(
            $LockPath,
            [System.IO.FileMode]::OpenOrCreate,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::None
        )

        try {
            {
                Set-StoredItem -Storage $Storage -Name 'Pokemon' -Value 'Bulbasaur' -ErrorAction Stop
            } | Should -Throw '*currently being written*'
        } finally {
            $LockStream.Dispose()
        }
    }
}
