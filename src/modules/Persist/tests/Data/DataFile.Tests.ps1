Describe 'Persist data file discovery and import' -Tag 'Data' {
    BeforeAll {
        Import-Module -Name (Join-Path $PSScriptRoot '..\..\Persist.psd1') -Force
    }

    BeforeEach {
        $Root = Join-Path $TestDrive 'data'
        $Middle = Join-Path $Root 'middle'
        $Leaf = Join-Path $Middle 'leaf'
        [void] (New-Item -ItemType Directory -Path $Leaf -Force)
    }

    It 'finds the nearest literal file and can pipe it to the importer' {
        Set-Content -LiteralPath (Join-Path $Root 'project[local].psd1') -Value "@{ Name = 'Root' }"
        Set-Content -LiteralPath (Join-Path $Middle 'project[local].psd1') -Value "@{ Name = 'Nearest' }"

        $File = Find-DataFile -Name 'project[local].psd1' -StartPath $Leaf -BoundaryPath $Root

        $File.FullName | Should -Be (Join-Path $Middle 'project[local].psd1')
        ($File | Import-DataFile).Name | Should -Be 'Nearest'
    }

    It 'includes the boundary but does not search beyond it' {
        Set-Content -LiteralPath (Join-Path $Root 'project.psd1') -Value '@{}'

        (Find-DataFile -Name 'project.psd1' -StartPath $Leaf -BoundaryPath $Root).FullName |
            Should -Be (Join-Path $Root 'project.psd1')

        Find-DataFile -Name 'project.psd1' -StartPath $Leaf -BoundaryPath $Middle |
            Should -BeNullOrEmpty
    }

    It 'uses the current location as the default starting directory' {
        Set-Content -LiteralPath (Join-Path $Root 'project.psd1') -Value '@{}'
        Push-Location $Leaf

        try {
            (Find-DataFile -Name 'project.psd1' -BoundaryPath $Root).FullName |
                Should -Be (Join-Path $Root 'project.psd1')
        } finally {
            Pop-Location
        }
    }

    It 'searches ancestors without requiring a boundary' {
        Set-Content -LiteralPath (Join-Path $Root 'project.psd1') -Value '@{}'

        (Find-DataFile -Name 'project.psd1' -StartPath $Leaf).FullName |
            Should -Be (Join-Path $Root 'project.psd1')
    }

    It 'rejects a boundary that is not an ancestor even if a file is found' {
        Set-Content -LiteralPath (Join-Path $Leaf 'project.psd1') -Value '@{}'
        $Other = Join-Path $Root 'other'
        [void] (New-Item -ItemType Directory -Path $Other)

        { Find-DataFile -Name 'project.psd1' -StartPath $Leaf -BoundaryPath $Other } |
            Should -Throw '*ancestor*'
    }

    It 'rejects directory paths as names and non-directory start paths' {
        $File = Join-Path $Root 'project.psd1'
        Set-Content -LiteralPath $File -Value '@{}'
        { Find-DataFile -Name '..\project.psd1' -StartPath $Leaf } | Should -Throw '*file name*'
        { Find-DataFile -Name 'project.psd1' -StartPath $File } | Should -Throw '*directory*'
    }

    It 'imports PowerShell data files as hashtables' {
        $Path = Join-Path $Root 'project.psd1'
        Set-Content -LiteralPath $Path -Value "@{ Name = 'Persist'; Options = @{ Enabled = `$true } }"

        $Data = Import-DataFile -LiteralPath $Path
        $Data | Should -BeOfType [hashtable]
        $Data.Name | Should -Be 'Persist'
        $Data.Options.Enabled | Should -BeTrue
    }

    It 'imports nested JSON objects and preserves empty, singleton, and nested arrays' {
        $Path = Join-Path $Root 'pester.json'

        [System.IO.File]::WriteAllText(
            $Path,
            '{"isRoot":true,"empty":[],"one":[{"Name":"Test"}],"nested":[[],[1],[1,2]],"nothing":null}'
        )

        $Data = Import-DataFile -LiteralPath $Path
        $Data | Should -BeOfType [hashtable]
        $Data.isRoot | Should -BeTrue
        ($Data.empty -is [array]) | Should -BeTrue
        $Data.empty.Count | Should -Be 0
        ($Data.one -is [array]) | Should -BeTrue
        $Data.one.Count | Should -Be 1
        $Data.one[0] | Should -BeOfType [hashtable]
        $Data.one[0].Name | Should -Be 'Test'
        $Data.nested.Count | Should -Be 3
        ($Data.nested[0] -is [array]) | Should -BeTrue
        $Data.nested[0].Count | Should -Be 0
        ($Data.nested[1] -is [array]) | Should -BeTrue
        $Data.nested[1].Count | Should -Be 1
        $Data.nested[2].Count | Should -Be 2
        $Data.ContainsKey('nothing') | Should -BeTrue
        $Data.nothing | Should -BeNullOrEmpty
    }

    It 'rejects a JSON array at the root even when it contains one object' {
        $Path = Join-Path $Root 'array.json'
        Set-Content -LiteralPath $Path -Value '[{"Name":"Test"}]'

        { Import-DataFile -LiteralPath $Path } | Should -Throw '*object at the root*'
    }

    It 'reports missing, malformed, and unsupported files' {
        $BadJson = Join-Path $Root 'bad.json'
        $BadPsd1 = Join-Path $Root 'bad.psd1'
        $Unsupported = Join-Path $Root 'data.txt'
        Set-Content -LiteralPath $BadJson -Value '{invalid}'
        Set-Content -LiteralPath $BadPsd1 -Value '@{ Name = }'
        Set-Content -LiteralPath $Unsupported -Value 'data'

        { Import-DataFile -LiteralPath (Join-Path $Root 'missing.json') } | Should -Throw
        { Import-DataFile -LiteralPath $BadJson } | Should -Throw
        { Import-DataFile -LiteralPath $BadPsd1 } | Should -Throw
        { Import-DataFile -LiteralPath $Unsupported } | Should -Throw '*Unsupported*'
    }
}
