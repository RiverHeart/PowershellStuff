Describe 'Find-Item' -Tag 'Helper' {
    BeforeAll {
        Import-Module -Name (Join-Path $PSScriptRoot '..\..\Persist.psd1') -Force
    }

    BeforeEach {
        $Root = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $A = Join-Path $Root 'a'
        $B = Join-Path $Root 'b'
        $Deep = Join-Path $A 'nested'
        [void] (New-Item -ItemType Directory -Path $Deep -Force)
        [void] (New-Item -ItemType Directory -Path $B -Force)
        Set-Content -LiteralPath (Join-Path $Root 'root.txt') -Value 'root'
        Set-Content -LiteralPath (Join-Path $Deep 'deep.txt') -Value 'deep'
        Set-Content -LiteralPath (Join-Path $B 'shallow.txt') -Value 'shallow'
    }

    It 'visits descendant directories depth-first by default without repeating results' {
        $Results = @(Find-Item -Name '*.txt' -Path $Root -File)

        $Results.Count | Should -Be 3
        $Results[0].Name | Should -Be 'root.txt'
        $Results[1].Name | Should -Be 'deep.txt'
        $Results[2].Name | Should -Be 'shallow.txt'
    }

    It 'visits all directories at a depth before descending further' {
        $Results = @(Find-Item -Name '*.txt' -Path $Root -File -SearchMode Breadth)

        $Results.Count | Should -Be 3
        $Results[0].Name | Should -Be 'root.txt'
        $Results[1].Name | Should -Be 'shallow.txt'
        $Results[2].Name | Should -Be 'deep.txt'
    }

    It 'applies name precedence within each directory without repeating results in <Mode> order' -TestCases @(
        @{ Mode = 'Depth'; Expected = @('second.txt', 'root.txt', 'deep.txt', 'special.txt', 'shallow.txt') }
        @{ Mode = 'Breadth'; Expected = @('second.txt', 'root.txt', 'special.txt', 'shallow.txt', 'deep.txt') }
    ) {
        param($Mode, $Expected)

        Set-Content -LiteralPath (Join-Path $Root 'second.txt') -Value 'second'
        Set-Content -LiteralPath (Join-Path $B 'special.txt') -Value 'special'

        $Results = @(Find-Item -Path $Root -File -SearchMode $Mode -UseNamePrecedence `
            -Name 'special*', 'second*', 'root*', 'deep*', 'shallow*', '*.txt')

        $Results.Count | Should -Be 5
        $Results.Name | Should -Be $Expected

        foreach ($Result in $Results) {
            $Result | Should -BeOfType [System.IO.FileInfo]
        }
    }

    It 'searches multiple piped roots together in breadth-first order' {
        $Second = Join-Path $TestDrive 'second'
        [void] (New-Item -ItemType Directory -Path $Second -Force)
        Set-Content -LiteralPath (Join-Path $Second 'second.txt') -Value 'second'

        $Results = @($Root, $Second | Find-Item -Name '*.txt' -File -SearchMode Breadth)

        $Results.Name | Should -Be @('root.txt', 'second.txt', 'shallow.txt', 'deep.txt')
    }

    It 'applies depth limits to both downward traversal modes' -TestCases @(
        @{ Mode = 'Depth' }
        @{ Mode = 'Breadth' }
    ) {
        param($Mode)

        $AtRoot = @(Find-Item -Name '*.txt' -Path $Root -File -SearchMode $Mode -MaxDepth 0)
        $OneLevel = @(Find-Item -Name '*.txt' -Path $Root -File -SearchMode $Mode -MaxDepth 1)

        $AtRoot.Name | Should -Be 'root.txt'
        $OneLevel.Count | Should -Be 2
        $OneLevel.Name | Should -Contain 'root.txt'
        $OneLevel.Name | Should -Contain 'shallow.txt'
    }

    It 'filters files, directories, multiple wildcard names, and predicates without pruning descent' {
        $Results = @(Find-Item -Path $Root -File -Name 'deep*', 'shallow*' -Predicate {
            $_.Name -like 'deep*'
        })

        $Directories = @(Find-Item -Path $Root -Directory -Name 'nest*')

        $Results.Count | Should -Be 1
        $Results[0].FullName | Should -Be (Join-Path $Deep 'deep.txt')
        $Directories.Count | Should -Be 1
        $Directories[0].FullName | Should -Be $Deep
    }

    It 'evaluates the predicate only after the name, type, include, and exclude filters pass' {
        [void] (New-Item -ItemType Directory -Path (Join-Path $Root 'root-directory'))
        Set-Content -LiteralPath (Join-Path $Root 'root-noinclude.txt') -Value 'not included'
        Set-Content -LiteralPath (Join-Path $Root 'root-excluded.txt') -Value 'excluded'
        $Seen = [System.Collections.Generic.List[string]]::new()

        $Results = @(Find-Item -Path $Root -File -Name 'root*', 'shallow*' `
            -Include 'root.txt', 'root-directory', 'root-excluded*', 'shallow*' `
            -Exclude 'root-excluded*', 'shallow*' -Predicate {
                $Seen.Add($_.FullName)
                return $true
            })

        $Results.FullName | Should -Be (Join-Path $Root 'root.txt')
        $Seen.Count | Should -Be 1
        $Seen[0] | Should -Be (Join-Path $Root 'root.txt')
    }

    It 'hides dotfiles and does not descend into dot directories unless hidden items are requested' {
        $DotDirectory = Join-Path $Root '.private'
        [void] (New-Item -ItemType Directory -Path $DotDirectory)
        Set-Content -LiteralPath (Join-Path $Root '.hidden.txt') -Value 'hidden'
        Set-Content -LiteralPath (Join-Path $DotDirectory 'inside.txt') -Value 'inside'

        $Default = @(Find-Item -Path $Root -File -Name '*.txt')
        $WithHidden = @(Find-Item -Path $Root -File -Name '*.txt' -Hidden)
        $WithForce = @(Find-Item -Path $Root -File -Name '*.txt' -Force)

        $Default.Count | Should -Be 3
        $WithHidden.Count | Should -Be 5
        $WithHidden.Name | Should -Contain '.hidden.txt'
        $WithHidden.Name | Should -Contain 'inside.txt'
        $WithForce.FullName | Should -Be $WithHidden.FullName
    }

    It 'includes files and descendants with the Windows hidden attribute only when requested' `
        -Skip:($env:OS -ne 'Windows_NT') {

        $HiddenDirectory = Join-Path $Root 'private'
        $HiddenFile = Join-Path $Root 'hidden.txt'
        [void] (New-Item -ItemType Directory -Path $HiddenDirectory)
        Set-Content -LiteralPath $HiddenFile -Value 'hidden'
        Set-Content -LiteralPath (Join-Path $HiddenDirectory 'inside.txt') -Value 'inside'
        $OriginalDirectoryAttributes = [System.IO.File]::GetAttributes($HiddenDirectory)
        $OriginalFileAttributes = [System.IO.File]::GetAttributes($HiddenFile)

        try {
            [System.IO.File]::SetAttributes(
                $HiddenDirectory, ($OriginalDirectoryAttributes -bor [System.IO.FileAttributes]::Hidden)
            )

            [System.IO.File]::SetAttributes(
                $HiddenFile, ($OriginalFileAttributes -bor [System.IO.FileAttributes]::Hidden)
            )

            $Default = @(Find-Item -Path $Root -File -Name '*.txt')
            $WithHidden = @(Find-Item -Path $Root -File -Name '*.txt' -Hidden)

            $Default.Count | Should -Be 3
            $WithHidden.Count | Should -Be 5
            $WithHidden.Name | Should -Contain 'hidden.txt'
            $WithHidden.Name | Should -Contain 'inside.txt'
        } finally {
            [System.IO.File]::SetAttributes($HiddenFile, $OriginalFileAttributes)
            [System.IO.File]::SetAttributes($HiddenDirectory, $OriginalDirectoryAttributes)
        }
    }

    It 'applies case sensitivity to <Filter> wildcard patterns' -TestCases @(
        @{
            Filter = 'Name'; NamePattern = 'ROOT*'; IncludePattern = '*'
            ExcludePattern = 'none*'; DefaultCount = 1; SensitiveCount = 0
        }

        @{
            Filter = 'Include'; NamePattern = 'root*'; IncludePattern = 'ROOT*'
            ExcludePattern = 'none*'; DefaultCount = 1; SensitiveCount = 0
        }

        @{
            Filter = 'Exclude'; NamePattern = 'root*'; IncludePattern = '*'
            ExcludePattern = 'ROOT*'; DefaultCount = 0; SensitiveCount = 1
        }
    ) {
        param($NamePattern, $IncludePattern, $ExcludePattern, $DefaultCount, $SensitiveCount)

        $Params = @{
            Path = $Root
            File = $true
            Name = $NamePattern
            Include = $IncludePattern
            Exclude = $ExcludePattern
        }

        @(Find-Item @Params).Count | Should -Be $DefaultCount
        @(Find-Item @Params -CaseSensitive).Count | Should -Be $SensitiveCount
    }

    It 'skips explicitly requested attributes even when hidden items are included' {
        $ReadOnlyFile = Join-Path $Root 'readonly.txt'
        Set-Content -LiteralPath $ReadOnlyFile -Value 'readonly'
        $OriginalAttributes = [System.IO.File]::GetAttributes($ReadOnlyFile)

        try {
            [System.IO.File]::SetAttributes(
                $ReadOnlyFile, ($OriginalAttributes -bor [System.IO.FileAttributes]::ReadOnly)
            )

            @(Find-Item -Path $Root -Name 'readonly.txt' -File -MaxDepth 0).Count | Should -Be 1

            @(Find-Item -Path $Root -Name 'readonly.txt' -File -MaxDepth 0 `
                -Hidden -AttributesToSkip ReadOnly).Count | Should -Be 0
        } finally {
            [System.IO.File]::SetAttributes($ReadOnlyFile, $OriginalAttributes)
        }
    }

    It 'applies multiple include and exclude patterns alongside name and predicate filters' {
        Set-Content -LiteralPath (Join-Path $Root 'root.log') -Value 'log'
        Set-Content -LiteralPath (Join-Path $Root 'ignored.log') -Value 'log'

        $Results = @(Find-Item -Path $Root -File -Name 'root*', 'deep*', 'shallow*' `
            -Include '*.txt', '*.log' -Exclude 'root.txt', 'shallow*' -Predicate {
                $_.Name -like '*.*'
            })

        $Results.Name | Should -Be @('root.log', 'deep.txt')
    }

    It 'filters results without pruning excluded or nonincluded directories in <Mode> order' -TestCases @(
        @{ Mode = 'Depth' }
        @{ Mode = 'Breadth' }
    ) {
        param($Mode)

        $Results = @(Find-Item -Path $Root -Name '*' -File -SearchMode $Mode `
            -Include 'deep*', 'shallow*' -Exclude 'a', 'nested', 'b')

        $Results.Count | Should -Be 2
        $Results.Name | Should -Contain 'deep.txt'
        $Results.Name | Should -Contain 'shallow.txt'
    }

    It 'filters directory results and upward searches by item name' {
        $Directories = @(Find-Item -Path $Root -Directory -Name '*' -Include 'n*' -Exclude 'no*')

        $Upward = @(Find-Item -Path $Deep -Direction Up -MaxDepth 2 -File -Name '*.txt' `
            -Exclude 'deep*')

        $Directories.FullName | Should -Be $Deep
        $Upward.Name | Should -Be 'root.txt'
    }

    It 'accepts literal paths and directory objects with wildcard characters in their names' {
        $Literal = Join-Path $Root 'literal[1]'
        [void] (New-Item -ItemType Directory -Path $Literal)
        Set-Content -LiteralPath (Join-Path $Literal 'literal.txt') -Value 'literal'

        (Find-Item -Name '*.txt' -LiteralPath $Literal -MaxDepth 0).FullName |
            Should -Be (Join-Path $Literal 'literal.txt')

        (Get-Item -LiteralPath $Literal | Find-Item -Name '*.txt' -MaxDepth 0).FullName |
            Should -Be (Join-Path $Literal 'literal.txt')
    }

    It 'expands wildcard paths and defaults to the current location' {
        $Results = @(Find-Item -Name '*.txt' -Path (Join-Path $Root '?') -File -MaxDepth 0)
        $Results.Name | Should -Be 'shallow.txt'

        Push-Location $Root

        try {
            (Find-Item -Name 'root.txt' -File -MaxDepth 0).FullName |
                Should -Be (Join-Path $Root 'root.txt')
        } finally {
            Pop-Location
        }
    }

    It 'searches upwards and resets the depth for each starting path' {
        Set-Content -LiteralPath (Join-Path $A 'parent.txt') -Value 'parent'
        $Results = @($Deep, $B | Find-Item -Name '*.txt' -File -Direction Up -MaxDepth 1)

        $Results.Name | Should -Be @('deep.txt', 'parent.txt', 'shallow.txt', 'root.txt')
    }

    It 'searches hidden ancestors without returning hidden items unless requested' `
        -Skip:($env:OS -ne 'Windows_NT') {

        $VisibleFile = Join-Path $A 'parent.txt'
        $HiddenFile = Join-Path $A 'hidden.txt'
        Set-Content -LiteralPath $VisibleFile -Value 'parent'
        Set-Content -LiteralPath $HiddenFile -Value 'hidden'
        $DirectoryAttributes = [System.IO.File]::GetAttributes($A)
        $FileAttributes = [System.IO.File]::GetAttributes($HiddenFile)

        try {
            [System.IO.File]::SetAttributes(
                $A, ($DirectoryAttributes -bor [System.IO.FileAttributes]::Hidden)
            )

            [System.IO.File]::SetAttributes(
                $HiddenFile, ($FileAttributes -bor [System.IO.FileAttributes]::Hidden)
            )

            $Default = @(Find-Item -LiteralPath $Deep -Name '*.txt' -File `
                -Direction Up -MaxDepth 2 -ErrorAction Stop)

            $WithHidden = @(Find-Item -LiteralPath $Deep -Name '*.txt' -File `
                -Direction Up -MaxDepth 2 -Hidden -ErrorAction Stop)

            $HiddenStart = @(Find-Item -LiteralPath $A -Name '*.txt' -File `
                -Direction Up -MaxDepth 0 -ErrorAction Stop)

            $Default.Name | Should -Be @('deep.txt', 'parent.txt', 'root.txt')
            $WithHidden.Name | Should -Contain 'hidden.txt'
            $HiddenStart.Name | Should -Be 'parent.txt'
        } finally {
            [System.IO.File]::SetAttributes($HiddenFile, $FileAttributes)
            [System.IO.File]::SetAttributes($A, $DirectoryAttributes)
        }
    }

    It 'returns no results for an empty pipeline and reports invalid options and paths' {
        @(@() | Find-Item -Name '*.txt').Count | Should -Be 0
        { Find-Item -Name '*' -Path $Root -File -Directory -ErrorAction Stop } | Should -Throw '*both*'

        { Find-Item -Name '*' -Path $Root -Direction Up -SearchMode Breadth -ErrorAction Stop } |
            Should -Throw '*Breadth-first*'

        { Find-Item -Name '*' -Path (Join-Path $Root 'missing') -ErrorAction Stop } |
            Should -Throw
    }

    It 'does not change the current location when importing the module' {
        Push-Location $Root

        try {
            Import-Module -Name (Join-Path $PSScriptRoot '..\..\Persist.psd1') -Force
            (Get-Location).Path | Should -Be $Root
        } finally {
            Pop-Location
        }
    }

    It 'tracks statistics for total, matched, and skipped items' {
        $Stats = $null

        Find-Item -Name '*.txt' -Path $Root -StatisticsVariable ([ref] $Stats) | Out-Null

        $Stats.TotalItems | Should -Be 7  # The 3 files and 4 directories that were found
        $Stats.TotalFiles | Should -Be 3  # The 3 files that were found
        $Stats.TotalDirectories | Should -Be 4  # The 4 directories that were traversed
        $Stats.MatchedItems | Should -Be 3  # The 3 files that matched the '*.txt' pattern
        $Stats.SkippedItems | Should -Be 3  # The 3 directories that were not matched
    }
}
