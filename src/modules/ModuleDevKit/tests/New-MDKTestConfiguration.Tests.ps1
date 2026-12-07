BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\ModuleDevKit.psd1') -Force -ErrorAction Stop
    $Root = Join-Path $TestDrive 'ConfigurationProject'
    $null = New-Item -Path (Join-Path $Root 'Tests\Unit') -ItemType Directory -Force
    $null = New-Item -Path (Join-Path $Root 'Tests\Integration') -ItemType Directory -Force
    $null = New-Item -Path (Join-Path $Root 'Tests\comma,path') -ItemType Directory -Force
    @'
{
  "isRoot": true,
  "TestSuites": [
    {
      "Name": "Unit",
      "Run": { "Path": ["Tests/Unit"] },
      "Filter": { "Tag": ["Unit"], "ExcludeTag": ["Slow"] },
      "Coverage": { "Path": ["Source.ps1"], "OutputFormat": "JaCoCo" }
    },
    {
      "Name": "Integration",
      "Run": { "Path": ["Tests/Integration"] }
    }
  ]
}
'@ | Set-Content -LiteralPath (Join-Path $Root 'pester.json')
}

Describe 'New-MDKTestConfiguration' {
    BeforeEach { Push-Location -LiteralPath $Root }
    AfterEach { Pop-Location }

    It 'builds one configuration per selected suite with resolved paths and filters' {
        $Targets = @(New-MDKTestConfiguration)
        $Targets | Should -HaveCount 2
        $Unit = $Targets | Where-Object TestSuiteName -eq 'Unit'
        $Unit.Configuration.Run.Path.Value | Should -Be (Join-Path $Root 'Tests\Unit')
        $Unit.Configuration.Run.PassThru.Value | Should -BeTrue
        $Unit.Configuration.Output.Verbosity.Value | Should -Be 'None'
        $Unit.Configuration.Filter.Tag.Value | Should -Be 'Unit'
        $Unit.Configuration.Filter.ExcludeTag.Value | Should -Be 'Slow'
    }

    It 'applies suite selection and explicit path and tag overrides' {
        $Target = New-MDKTestConfiguration -TestSuite Unit -Path 'Tests\Integration' `
            -Tag Selected -ExcludeTag Ignored -DetailedOutput

        $Target.TestSuiteName | Should -Be 'Unit'
        $Target.Configuration.Run.Path.Value | Should -Be (Join-Path $Root 'Tests\Integration')
        $Target.Configuration.Filter.Tag.Value | Should -Be 'Selected'
        $Target.Configuration.Filter.ExcludeTag.Value | Should -Be 'Ignored'
        $Target.Configuration.Output.Verbosity.Value | Should -Be 'Detailed'
    }

    It 'configures coverage without running Pester' {
        $Target = New-MDKTestConfiguration -TestSuite Unit -CoverageMode Full
        $Target.Configuration.CodeCoverage.Enabled.Value | Should -BeTrue
        $Target.Configuration.CodeCoverage.Path.Value | Should -Be (Join-Path $Root 'Source.ps1')
        $Target.Configuration.CodeCoverage.UseBreakpoints.Value | Should -BeFalse
        $Target.Configuration.CodeCoverage.OutputPath.Value |
            Should -Be (Join-Path $Root 'artifacts\coverage\ConfigurationProject.Unit.coverage.xml')
    }

    It 'accepts a coverage percentage target of <Value>' -ForEach @(
        @{ Value = 70 }
        @{ Value = 70.5 }
    ) {
        $ConfigPath = Join-Path $Root 'pester.json'
        $OriginalConfig = Get-Content -LiteralPath $ConfigPath -Raw
        try {
            $Config = $OriginalConfig | ConvertFrom-Json
            $Config.TestSuites[0].Coverage | Add-Member -NotePropertyName CoveragePercentTarget -NotePropertyValue $Value
            $Config | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ConfigPath

            $Target = New-MDKTestConfiguration -TestSuite Unit -CoverageMode Full
            $Target.Configuration.CodeCoverage.CoveragePercentTarget.Value | Should -Be ([decimal] $Value)
        } finally {
            Set-Content -LiteralPath $ConfigPath -Value $OriginalConfig -NoNewline
        }
    }

    It 'supports both literal commas in paths and comma-separated path arguments' {
        $Literal = New-MDKTestConfiguration -TestSuite Unit -Path 'Tests\comma,path'
        $Literal.Configuration.Run.Path.Value | Should -Be (Join-Path $Root 'Tests\comma,path')

        $Multiple = New-MDKTestConfiguration -TestSuite Unit -Path 'Tests\Unit,Tests\Integration'
        $Multiple.Configuration.Run.Path.Value | Should -Be @(
            (Join-Path $Root 'Tests\Unit')
            (Join-Path $Root 'Tests\Integration')
        )
    }

    It 'rejects unknown targets, missing paths, and absent coverage' {
        { New-MDKTestConfiguration -Project Missing } | Should -Throw '*No test target matches*'
        { New-MDKTestConfiguration -TestSuite Unit -Path missing } | Should -Throw '*Suite path was not found*'
        { New-MDKTestConfiguration -TestSuite Integration -CoverageMode Full } |
            Should -Throw '*does not define Coverage*'
    }
}
