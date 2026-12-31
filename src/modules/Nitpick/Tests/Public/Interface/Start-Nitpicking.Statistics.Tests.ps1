BeforeAll {
    Import-Module -Name "$PSScriptRoot\..\..\..\Nitpick.psd1" -Force
    . "$PSScriptRoot\..\..\Support\RuleDiscoveryFixture.ps1"

    $RuleId = 'Nitpick/TypeTestWithUnaryNot'

    function Get-TestStatistics {
        param ([hashtable] $Parameters)

        $Summary = Start-Nitpicking @Parameters -Output Object |
            Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Summary.Statistics
    }
}

AfterAll {
    Remove-Module -Name Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'Start-Nitpicking statistics' {
    It 'records each target and rolls executed rules up across targets' {
        Set-Content -LiteralPath "$TestDrive\a.ps1" -Value 'if (-not ($x -is [int])) {}'
        Set-Content -LiteralPath "$TestDrive\b.ps1" -Value '$x = 1'
        Set-Content -LiteralPath "$TestDrive\c.ps1" -Value "# nitpick disable-target $RuleId"

        $Statistics = Get-TestStatistics @{ Path = $TestDrive; IncludeRule = $RuleId }

        $Statistics.Targets | Should -HaveCount 3
        $Statistics.Targets.ExecutedRuleCount | Should -Be 1, 1, 0
        $Statistics.Targets.Rules.Status | Should -Be 'Executed', 'Executed', 'Suppressed'
        $Statistics.Targets.Rules.FindingCount | Should -Be 1, 0, 0
        $Statistics.Targets[0].Rules[0].ReanalysisDuration | Should -BeNullOrEmpty

        $Rollup = $Statistics.Rules
        $Rollup.InvocationCount | Should -Be 2
        $Rollup.ReanalysisCount | Should -Be 0
        $Executed = @($Statistics.Targets[0..1].Rules.AnalysisDuration.Ticks)
        $Rollup.AnalysisDuration.Ticks | Should -Be ($Executed[0] + $Executed[1])
        $Rollup.MaxAnalysisDuration.Ticks | Should -Be ([Math]::Max($Executed[0], $Executed[1]))
    }

    It 'fills StatisticsVariable in text mode even when the severity threshold errors' {
        $Statistics = $null

        $Output = Start-Nitpicking `
            -Script 'if (-not ($x -is [int])) {}' `
            -IncludeRule $RuleId `
            -ErrorOn Information `
            -NoSummary `
            -StatisticsVariable ([ref] $Statistics) `
            -ErrorVariable RunError `
            -ErrorAction SilentlyContinue

        $RunError | Should -Not -BeNullOrEmpty
        $Output | Should -BeOfType [string]
        $Statistics.Rules.RuleId | Should -Be $RuleId
        $Statistics.Targets | Should -HaveCount 1
    }

    It 'skips the second pass when no correction changes the target' {
        $Statistics = Get-TestStatistics @{ Script = '$x = 1'; IncludeRule = $RuleId; FixMode = 'Preview' }

        $Statistics.Targets[0].Rules[0].ReanalysisDuration | Should -BeNullOrEmpty
        $Statistics.Rules.ReanalysisCount | Should -Be 0
    }

    It 'records the second pass separately in fix modes' {
        $Statistics = Get-TestStatistics @{
            Script = 'if (-not ($x -is [int])) {}'
            IncludeRule = $RuleId
            FixMode = 'Preview'
        }

        $Statistics.Targets[0].Rules[0].ReanalysisDuration | Should -BeGreaterThan ([timespan]::Zero)
        $Statistics.Rules.ReanalysisCount | Should -Be 1
        $Statistics.Rules.InvocationCount | Should -Be 1
    }
}
