BeforeAll {
    Import-Module "$PSScriptRoot\..\..\..\Nitpick.psd1" -Force
    . "$PSScriptRoot\..\..\Support\RuleDiscoveryFixture.ps1"
}

AfterAll {
    Remove-Module Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'Start-Nitpicking configuration discovery' {
    BeforeEach {
        $Root = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $Nested = Join-Path $Root 'module\child'
        [void] (New-Item -Path $Nested -ItemType Directory -Force)
        Push-Location -LiteralPath $Nested
    }

    AfterEach {
        Pop-Location
    }

    It 'discovers an ancestor config and enables its opt-in rule with the other defaults' {
        Set-Content -LiteralPath (Join-Path $Root 'nitpick.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        $Results = @(Start-Nitpicking -Script '$badName = 1' -Output Object -ErrorAction Stop)
        $Results.RuleId | Should -Contain 'Nitpick/PascalCaseVariableName'

        ($Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }).RuleCount |
            Should -BeGreaterThan 1
    }

    It 'uses the nearest config rather than merging with its parent' {
        Set-Content -LiteralPath (Join-Path $Root 'nitpick.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        Set-Content -LiteralPath (Join-Path (Split-Path $Nested -Parent) 'nitpick.config.psd1') -Value '@{}'

        $Results = @(Start-Nitpicking -Script '$badName = 1' -Output Object -ErrorAction Stop)
        $Results.RuleId | Should -Not -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'prefers nitpick.config.psd1 when both names are configurations in the same directory' {
        Set-Content -LiteralPath (Join-Path $Nested 'nitpick.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        Set-Content -LiteralPath (Join-Path $Nested 'nitpick.config.psd1') -Value '@{}'

        $Results = @(Start-Nitpicking -Script '$badName = 1' -Output Object -ErrorAction Stop)
        $Results.RuleId | Should -Not -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'prefers a nearer nitpick.psd1 over an ancestor nitpick.config.psd1' {
        Set-Content -LiteralPath (Join-Path $Root 'nitpick.config.psd1') -Value '@{}'

        Set-Content -LiteralPath (Join-Path $Nested 'nitpick.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        $Results = @(Start-Nitpicking -Script '$badName = 1' -Output Object -ErrorAction Stop)
        $Results.RuleId | Should -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'uses nitpick.config.psd1 when a module manifest occupies nitpick.psd1' {
        $Directory = Split-Path $Nested -Parent

        Set-Content -LiteralPath (Join-Path $Directory 'nitpick.psd1') -Value @'
@{ ModuleVersion = '1.0'; GUID = '4aee8e09-4f4a-4f23-a3a6-39cda39979a1' }
'@

        Set-Content -LiteralPath (Join-Path $Directory 'nitpick.config.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        $Results = @(Start-Nitpicking -Script '$badName = 1' -Output Object -ErrorAction Stop)
        $Results.RuleId | Should -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'does not read nitpick.psd1 when nitpick.config.psd1 exists in the same directory' {
        Set-Content -LiteralPath (Join-Path $Nested 'nitpick.psd1') -Value '@{ Bad ='

        Set-Content -LiteralPath (Join-Path $Nested 'nitpick.config.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        $Results = @(Start-Nitpicking -Script '$badName = 1' -Output Object -ErrorAction Stop)
        $Results.RuleId | Should -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'lets explicit empty configuration bypass discovery' {
        Set-Content -LiteralPath (Join-Path $Root 'nitpick.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        $Results = @(Start-Nitpicking -Script '$badName = 1' -ConfigData @{} -Output Object -ErrorAction Stop)
        $Results.RuleId | Should -Not -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'uses the working directory configuration rather than a target directory configuration' {
        Set-Content -LiteralPath (Join-Path $Root 'nitpick.psd1') -Value @'
@{ Rules = @{ 'Nitpick/PascalCaseVariableName' = @{ Enabled = $true } } }
'@

        Set-Content -LiteralPath (Join-Path $Nested 'nitpick.psd1') -Value '@{}'
        $Target = Join-Path $Nested 'target.ps1'
        Set-Content -LiteralPath $Target -Value '$badName = 1'

        Push-Location -LiteralPath $Root

        try {
            $Results = @(Start-Nitpicking -Path $Target -Output Object -ErrorAction Stop)
        } finally {
            Pop-Location
        }

        $Results.RuleId | Should -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'reads a discovered configuration only once' {
        $Path = Join-Path $Root 'nitpick.psd1'
        Set-Content -LiteralPath $Path -Value '@{}'

        Mock Import-DataFile -ModuleName Nitpick {
            Persist\Import-DataFile -LiteralPath $LiteralPath
        }

        Start-Nitpicking -Script '$Value = 1' -Output Object -ErrorAction Stop | Out-Null

        Should -Invoke Import-DataFile -ModuleName Nitpick -Times 1 -Exactly `
            -ParameterFilter { $LiteralPath -eq $Path }
    }

    It 'does not discover filesystem configuration from a non-filesystem location' {
        Push-Location Env:\

        try {
            $Results = @(Start-Nitpicking -Script '$badName = 1' -Output Object -ErrorAction Stop)
        } finally {
            Pop-Location
        }

        $Results.RuleId | Should -Not -Contain 'Nitpick/PascalCaseVariableName'
    }

    It 'reports malformed discovered data rather than falling back to an ancestor' {
        Set-Content -LiteralPath (Join-Path $Root 'nitpick.psd1') -Value '@{}'
        Set-Content -LiteralPath (Join-Path $Nested 'nitpick.psd1') -Value '@{ Bad ='

        { Start-Nitpicking -Script '$Value = 1' -ErrorAction Stop } | Should -Throw
    }
}
