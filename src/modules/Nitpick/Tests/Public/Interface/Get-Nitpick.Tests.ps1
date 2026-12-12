BeforeAll {
    Import-Module -Name "$PSScriptRoot/../../../Nitpick.psd1" -Force
}

AfterAll {
    Remove-Module -Name Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'Get-Nitpick' {
    BeforeEach {
        InModuleScope Nitpick {
            $Registry = Get-NitpickRegistry
            $Registry.Nitpicks.Clear()
            $Registry.Nitpicks['Style-Alpha'] = [pscustomobject] @{
                Name = 'Style-Alpha'
                Id = 'Style-Alpha'
                Namespace = 'StyleRules'
                Category = 'Style'
            }
            $Registry.Nitpicks['Style-Beta'] = [pscustomobject] @{
                Name = 'Style-Beta'
                Id = 'Style-Beta'
                Namespace = 'StyleRules'
                Category = 'Style'
            }
            $Registry.Nitpicks['Quality-Alpha'] = [pscustomobject] @{
                Name = 'Quality-Alpha'
                Id = 'Quality-Alpha'
                Namespace = 'QualityRules'
                Category = 'Quality'
            }
        }
    }

    It 'returns all registered rules by default' {
        $Rules = Get-Nitpick

        $Rules.Count | Should -Be 3
        $Rules.Name | Should -Contain 'Style-Alpha'
        $Rules.Name | Should -Contain 'Quality-Alpha'
    }

    It 'filters rules by category' {
        $Rules = Get-Nitpick -Category Quality

        $Rules.Count | Should -Be 1
        $Rules[0].Name | Should -Be 'Quality-Alpha'
    }

    It 'matches any of multiple category patterns' {
        $Rules = Get-Nitpick -Category 'St*', 'Quality'

        $Rules.Count | Should -Be 3
        $Rules.Name | Should -Contain 'Style-Alpha'
        $Rules.Name | Should -Contain 'Style-Beta'
        $Rules.Name | Should -Contain 'Quality-Alpha'
    }

    It 'matches any of multiple module patterns and excludes modules afterward' {
        $Included = Get-Nitpick -Module 'Style*', 'Quality*'
        $Included.Count | Should -Be 3

        $Excluded = Get-Nitpick -Module '*Rules' -ExcludeModule 'Style*'
        $Excluded.Count | Should -Be 1
        $Excluded[0].Name | Should -Be 'Quality-Alpha'
    }

    It 'returns a rule by exact name' {
        $Rules = Get-Nitpick -Name 'Style-Alpha'

        $Rules.Count | Should -Be 1
        $Rules[0].Name | Should -Be 'Style-Alpha'
    }

    It 'returns no rule when an exact name is not registered' {
        $Rules = Get-Nitpick -Name 'Missing-Rule'

        $Rules.Count | Should -Be 0
    }

    It 'matches exact local names across namespaces or a qualified ID' {
        InModuleScope Nitpick {
            $Registry = Get-NitpickRegistry
            $Registry.Nitpicks['Local/Shared'] = [pscustomobject] @{
                Name = 'Shared'
                Id = 'Local/Shared'
                Category = 'Quality'
            }
            $Registry.Nitpicks['Other/Shared'] = [pscustomobject] @{
                Name = 'Shared'
                Id = 'Other/Shared'
                Category = 'Quality'
            }
        }

        $LocalMatches = Get-Nitpick -Name 'shared'
        $LocalMatches.Count | Should -Be 2
        $LocalMatches.Id | Should -Contain 'Local/Shared'
        $LocalMatches.Id | Should -Contain 'Other/Shared'

        $Qualified = Get-Nitpick -Name 'local/shared'
        $Qualified.Count | Should -Be 1
        $Qualified[0].Id | Should -Be 'Local/Shared'

        (Get-Nitpick -Name 'Sha*').Count | Should -Be 2
    }

    It 'combines name and Category filters' {
        $Rules = Get-Nitpick -Name 'Style-Alpha' -Category Style

        $Rules.Count | Should -Be 1
        $Rules[0].Name | Should -Be 'Style-Alpha'
    }

    It 'filters rules by wildcard include patterns' {
        $Rules = Get-Nitpick -Name '*-Alpha'

        $Rules.Count | Should -Be 2
        $Rules.Name | Should -Contain 'Style-Alpha'
        $Rules.Name | Should -Contain 'Quality-Alpha'
    }

    It 'matches any of multiple include patterns' {
        $Rules = Get-Nitpick -Name 'Style-Beta', 'Quality-*'

        $Rules.Count | Should -Be 2
        $Rules.Name | Should -Contain 'Style-Beta'
        $Rules.Name | Should -Contain 'Quality-Alpha'
    }

    It 'filters rules by wildcard exclude patterns' {
        $Rules = Get-Nitpick -ExcludeRule 'Style-*'

        $Rules.Count | Should -Be 1
        $Rules[0].Name | Should -Be 'Quality-Alpha'
    }

    It 'applies exclusions after inclusions' {
        $Rules = Get-Nitpick -Name '*-Alpha' -ExcludeRule 'Quality-*'

        $Rules.Count | Should -Be 1
        $Rules[0].Name | Should -Be 'Style-Alpha'
    }
}
