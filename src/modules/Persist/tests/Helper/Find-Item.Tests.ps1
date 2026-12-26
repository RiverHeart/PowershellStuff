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
}
