BeforeAll {
    $ModuleManifest = Join-Path -Path $PSScriptRoot -ChildPath '../ModuleDevKit.psd1'
    Import-Module $ModuleManifest -Force -ErrorAction Stop
}

Describe 'ModuleDevKit smoke tests' {
    It 'exports the documented public commands' {
        $ExpectedCommands = @(
            'Build-MDKModule'
            'Compress-MDKModule'
            'Format-MDKTestResult'
            'Get-GitIgnoreFile'
            'Get-GitRepositoryRoot'
            'Install-MDKBootstrap'
            'Invoke-MDKModuleBuild'
            'Invoke-MDKNewCodeGate'
            'Invoke-MDKTest'
            'Invoke-MDKTestCoverage'
            'New-MDKProject'
            'New-MDKTestConfiguration'
            'Test-GitIgnoredPath'
        )

        $ActualCommands = @(
            Get-Command -Module ModuleDevKit |
                Select-Object -ExpandProperty Name
        )

        $ActualCommands | Should -Be $ExpectedCommands
    }

    It 'creates a standalone project test config with a direct Run target' {
        New-MDKProject -Name BootstrapProject -Directory $TestDrive -Confirm:$false

        $ProjectRoot = Join-Path -Path $TestDrive -ChildPath 'BootstrapProject'
        $PesterConfig = Get-Content -Raw -LiteralPath (Join-Path $ProjectRoot 'pester.json') |
            ConvertFrom-Json

        $PesterConfig.isRoot | Should -BeTrue
        $PesterConfig.Run.Path | Should -Be @('tests')
        (Test-Path -LiteralPath (Join-Path $ProjectRoot 'tests') -PathType Container) |
            Should -BeTrue
    }

    It 'infers the project name from a positional destination path' {
        $ProjectRoot = Join-Path -Path $TestDrive -ChildPath 'ImplicitBootstrapProject'
        New-MDKProject $ProjectRoot -Bare -Confirm:$false

        (Test-Path -LiteralPath (Join-Path $ProjectRoot 'ImplicitBootstrapProject.psd1')) |
            Should -BeTrue
        (Test-Path -LiteralPath (Join-Path $ProjectRoot 'ImplicitBootstrapProject.psm1')) |
            Should -BeTrue
    }

    It 'lists configured projects and test targets' {
        $EscapedModuleManifest = $ModuleManifest.Replace("'", "''")
        $RepositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
        $EscapedRepositoryRoot = $RepositoryRoot.Replace("'", "''")
        $Command = @"
Import-Module -Name '$EscapedModuleManifest' -Force -ErrorAction Stop
Set-Location -LiteralPath '$EscapedRepositoryRoot'
Invoke-MDKTest -ListSuites
"@
        $Output = @(& pwsh -NoProfile -NonInteractive -Command $Command 2>&1) | Out-String

        $Output | Should -Match 'ModuleDevKit -> .*src[\\/]+modules[\\/]+ModuleDevKit[\\/]+pester\.json'
    }

    It 'runs a suite-relative focused test and restores the caller location' {
        $Sandbox = Join-Path -Path $TestDrive -ChildPath 'runner-sandbox'
        $SuiteDirectory = Join-Path -Path $Sandbox -ChildPath 'Suite'
        $TestsDirectory = Join-Path -Path $SuiteDirectory -ChildPath 'Tests'
        New-Item -Path $TestsDirectory -ItemType Directory -Force | Out-Null

        @'
{
    "isRoot": true,
    "TestSuites": [
        {
            "Name": "Smoke",
            "ConfigPath": "Suite/pester.json"
        }
    ]
}
'@ | Set-Content -Path (Join-Path -Path $Sandbox -ChildPath 'pester.json')

        @'
{
    "TestSuite": "Smoke",
    "Run": {
        "Path": [
            "Tests"
        ]
    },
    "Coverage": {
        "Path": [
            "Coverage.ps1"
        ],
        "CoveragePercentTarget": 70,
        "OutputFormat": "JaCoCo",
        "OutputPath": "artifacts/coverage/Smoke.coverage.xml",
        "ExcludeTests": true
    }
}
'@ | Set-Content -Path (Join-Path -Path $SuiteDirectory -ChildPath 'pester.json')

        @'
function Test-SmokeCoverage {
    Write-Output $true
}
'@ | Set-Content -Path (Join-Path -Path $SuiteDirectory -ChildPath 'Coverage.ps1')

        @'
Describe 'Smoke' {
    BeforeAll {
        . (Join-Path -Path $PSScriptRoot -ChildPath '../Coverage.ps1')
    }

    It 'passes' {
        Test-SmokeCoverage | Should -BeTrue
    }
}
'@ | Set-Content -Path (Join-Path -Path $TestsDirectory -ChildPath 'Smoke.Tests.ps1')

        $EscapedSandbox = $Sandbox.Replace("'", "''")
        $EscapedManifest = $ModuleManifest.Replace("'", "''")
        $Command = @"
Import-Module -Name '$EscapedManifest' -Force -ErrorAction Stop
Set-Location -LiteralPath '$EscapedSandbox'
Invoke-MDKTest -Suite Smoke -CoverageMode Full -ExitOnError
if ((Get-Location).Path -ne '$EscapedSandbox') {
    throw 'Invoke-MDKTest did not restore the caller location.'
}
if (-not (Test-Path -LiteralPath '$EscapedSandbox/artifacts/coverage/Smoke.coverage.xml')) {
    throw 'Invoke-MDKTest did not create the configured coverage report.'
}
Invoke-MDKTestCoverage -TestSuite Smoke
"@

        $Output = @(& pwsh -NoProfile -NonInteractive -Command $Command 2>&1)
        $LASTEXITCODE | Should -Be 0
        $OutputText = $Output | Out-String
        $OutputText | Should -Match 'Tests Passed: 1, Failed: 0'
        $OutputText | Should -Match "Coverage Mode: Full"
    }

    It 'requires project selection for multiple projects and supports discovery and wildcards' {
        $Sandbox = Join-Path -Path $TestDrive -ChildPath 'project-runner-sandbox'
        $FirstProject = Join-Path -Path $Sandbox -ChildPath 'First'
        $FirstUnitTests = Join-Path -Path $FirstProject -ChildPath 'Tests/Unit'
        $FirstIntegrationTests = Join-Path -Path $FirstProject -ChildPath 'Tests/Integration'
        $SecondProject = Join-Path -Path $Sandbox -ChildPath 'Second'
        $SecondTests = Join-Path -Path $SecondProject -ChildPath 'Tests'
        $SingleProject = Join-Path -Path $Sandbox -ChildPath 'Single'
        $SingleTests = Join-Path -Path $SingleProject -ChildPath 'tests'
        New-Item -Path $FirstUnitTests, $FirstIntegrationTests, $SecondTests, $SingleTests `
            -ItemType Directory -Force | Out-Null

        "@{ Name = 'First' }" |
            Set-Content -LiteralPath (Join-Path $FirstProject 'project.psd1')
        "@{ Name = 'Second' }" |
            Set-Content -LiteralPath (Join-Path $SecondTests 'project.psd1')
        'test: { Invoke-MDKTest }' |
            Set-Content -LiteralPath (Join-Path $FirstProject 'taskfile.ps1')

        @'
{
    "isRoot": true,
    "Projects": [
        {
            "Name": "First",
            "ConfigPath": "First/pester.json"
        },
        {
            "Name": "Second",
            "ConfigPath": "Second/pester.json"
        }
    ]
}
'@ | Set-Content -Path (Join-Path -Path $Sandbox -ChildPath 'pester.json')

        @'
{
    "TestSuites": [
        {
            "Name": "Unit",
            "Run": {
                "Path": ["Tests/Unit"]
            },
            "Coverage": {
                "Path": ["Coverage.ps1"],
                "OutputFormat": "JaCoCo",
                "ExcludeTests": true
            }
        },
        {
            "Name": "Integration",
            "Run": {
                "Path": ["Tests/Integration"]
            }
        }
    ]
}
'@ | Set-Content -Path (Join-Path -Path $FirstProject -ChildPath 'pester.json')

        @'
function Get-UnitCoverage {
    Write-Output $true
}
'@ | Set-Content -Path (Join-Path -Path $FirstProject -ChildPath 'Coverage.ps1')

        @'
{
    "Run": {
        "Path": ["Tests"]
    }
}
'@ | Set-Content -Path (Join-Path -Path $SecondProject -ChildPath 'pester.json')

        @'
{
    "isRoot": true,
    "Run": {
        "Path": ["tests"]
    }
}
'@ | Set-Content -Path (Join-Path -Path $SingleProject -ChildPath 'pester.json')

        @'
Describe 'First unit suite' {
    BeforeAll {
        . (Join-Path -Path $PSScriptRoot -ChildPath '../../Coverage.ps1')
    }

    It 'passes' {
        Get-UnitCoverage | Should -BeTrue
    }
}
'@ | Set-Content -Path (Join-Path -Path $FirstUnitTests -ChildPath 'Unit.Tests.ps1')

        @'
Describe 'First integration suite' {
    It 'passes' {
        $true | Should -BeTrue
    }
}
'@ | Set-Content -Path (Join-Path -Path $FirstIntegrationTests -ChildPath 'Integration.Tests.ps1')

        @'
Describe 'Second project' {
    It 'passes' {
        $true | Should -BeTrue
    }
}
'@ | Set-Content -Path (Join-Path -Path $SecondTests -ChildPath 'Second.Tests.ps1')

        @'
Describe 'Single project' {
    It 'passes' {
        $true | Should -BeTrue
    }
}
'@ | Set-Content -Path (Join-Path -Path $SingleTests -ChildPath 'Single.Tests.ps1')

        $EscapedSandbox = $Sandbox.Replace("'", "''")
        $EscapedModuleManifest = $ModuleManifest.Replace("'", "''")
        $Command = @"
Import-Module -Name '$EscapedModuleManifest' -Force -ErrorAction Stop
Set-Location -LiteralPath '$EscapedSandbox'
foreach (`$Selection in @(@{}, @{ TestSuite = 'Unit' }, @{ ListTags = `$true })) {
    `$SelectionError = `$null
    try {
        Invoke-MDKTest @Selection -ErrorAction Stop | Out-Null
    } catch {
        `$SelectionError = `$_
    }
    if (`$null -eq `$SelectionError -or "`$SelectionError" -notlike '*Multiple projects are configured*') {
        throw 'A multi-project run without a project selector did not report a selection error.'
    }
    if ((Get-Location).Path -ne '$EscapedSandbox') {
        throw 'A project selection error did not restore the caller location.'
    }
}
`$AllResults = @(Invoke-MDKTest -Project '*' -PassThru)
if (`$AllResults.Count -ne 3 -or (`$AllResults | Measure-Object -Property PassedCount -Sum).Sum -ne 3) {
    throw 'The explicit all-project wildcard did not execute all three configured project suites.'
}
`$WildcardResults = @(Invoke-MDKTest -Project 'f*' -PassThru)
if (`$WildcardResults.Count -ne 2 -or (`$WildcardResults | Measure-Object -Property PassedCount -Sum).Sum -ne 2) {
    throw 'A project wildcard did not select only matching projects and their suites.'
}
`$WildcardSuiteResults = @(Invoke-MDKTest -Project '*' -TestSuite Unit -PassThru)
if (`$WildcardSuiteResults.Count -ne 1 -or `$WildcardSuiteResults[0].PassedCount -ne 1) {
    throw 'A project wildcard did not respect the suite selector.'
}
`$SelectionError = `$null
try {
    Invoke-MDKTest -Project 'Missing*' -ErrorAction Stop | Out-Null
} catch {
    `$SelectionError = `$_
}
if (`$null -eq `$SelectionError -or "`$SelectionError" -notlike '*Unknown project*') {
    throw 'An unmatched project wildcard did not report an error.'
}
`$FirstResults = @(Invoke-MDKTest -Project First -PassThru)
if (`$FirstResults.Count -ne 2 -or (`$FirstResults | Measure-Object -Property PassedCount -Sum).Sum -ne 2) {
    throw 'Project selection without a suite selector did not run all of that project suites.'
}
foreach (`$RelativeDirectory in @('First', 'First\Tests\Unit')) {
    `$CallerDirectory = Join-Path '$EscapedSandbox' `$RelativeDirectory
    Set-Location -LiteralPath `$CallerDirectory
    `$LocalResults = @(Invoke-MDKTest -PassThru)
    if (`$LocalResults.Count -ne 2 -or (`$LocalResults | Measure-Object -Property PassedCount -Sum).Sum -ne 2) {
        throw 'Project discovery did not run only the nearest project suites.'
    }
    if ((Get-Location).Path -ne `$CallerDirectory) {
        throw 'Project discovery did not preserve the caller location.'
    }
}
pw test
if (-not `$?) {
    throw 'The discovered project test task failed.'
}
`$OverrideResults = @(Invoke-MDKTest -Project Second -PassThru)
if (`$OverrideResults.Count -ne 1 -or `$OverrideResults[0].PassedCount -ne 1) {
    throw 'An explicit project did not override discovery.'
}
Set-Location -LiteralPath (Join-Path '$EscapedSandbox' 'Second\Tests')
`$NearestResults = @(Invoke-MDKTest -PassThru)
if (`$NearestResults.Count -ne 1 -or `$NearestResults[0].PassedCount -ne 1) {
    throw 'Discovery did not use Name from the nearest project file.'
}
`$ExplicitSuiteResults = @(Invoke-MDKTest -Project First -TestSuite Unit -PassThru)
if (`$ExplicitSuiteResults.Count -ne 1 -or `$ExplicitSuiteResults[0].PassedCount -ne 1) {
    throw 'An explicit suite did not override discovery.'
}
Set-Location -LiteralPath '$EscapedSandbox'
`$UnitResults = @(Invoke-MDKTest -Project First -TestSuite Unit -PassThru)
if (`$UnitResults.Count -ne 1 -or `$UnitResults[0].PassedCount -ne 1) {
    throw 'Project and suite selection did not restrict execution to the Unit suite.'
}
Invoke-MDKTestCoverage -Project First -TestSuite Unit -CoverageMode Full
if (-not (Test-Path -LiteralPath (Join-Path '$EscapedSandbox' 'artifacts/coverage/First.Unit.coverage.xml'))) {
    throw 'Coverage did not resolve a project and suite from the Projects manifest.'
}
'{"isRoot": true, "Projects": [{"Name": "First", "ConfigPath": "First/pester.json"}]}' |
    Set-Content -LiteralPath (Join-Path '$EscapedSandbox' 'pester.json')
`$OnlyProjectResults = @(Invoke-MDKTest -PassThru)
if (`$OnlyProjectResults.Count -ne 2 -or (`$OnlyProjectResults | Measure-Object -Property PassedCount -Sum).Sum -ne 2) {
    throw 'A single configured project with multiple suites was not selected automatically.'
}
Set-Location -LiteralPath (Join-Path '$EscapedSandbox' 'Single')
`$SingleResults = @(Invoke-MDKTest -PassThru)
if (`$SingleResults.Count -ne 1 -or `$SingleResults[0].PassedCount -ne 1) {
    throw 'A standalone Run config did not execute without a suite selector.'
}
"@

        $Output = @(& pwsh -NoProfile -NonInteractive -Command $Command 2>&1)
        $LASTEXITCODE | Should -Be 0
        ($Output | Out-String) | Should -Match 'Tests Passed: 1, Failed: 0'
    }

    It 'reports <Reason> instead of falling back to all projects' -ForEach @(
        @{
            Reason = 'a missing project name'
            ProjectFileContent = '@{}'
            ExpectedError = 'must define a non-empty Name'
        }
        @{
            Reason = 'an invalid project file'
            ProjectFileContent = '@{ Name ='
            ExpectedError = 'could not be parsed'
        }
        @{
            Reason = 'an unconfigured project'
            ProjectFileContent = "@{ Name = 'Unconfigured' }"
            ExpectedError = "Unknown project 'Unconfigured'"
        }
    ) {
        $Sandbox = Join-Path $TestDrive 'invalid-project-sandbox'
        $ProjectDirectory = Join-Path $Sandbox 'Project'
        $null = New-Item -Path $ProjectDirectory -ItemType Directory -Force
        '{"isRoot": true, "Run": {"Path": ["Project"]}}' |
            Set-Content -LiteralPath (Join-Path $Sandbox 'pester.json')
        $ProjectFileContent |
            Set-Content -LiteralPath (Join-Path $ProjectDirectory 'project.psd1')
        $Command = @"
`$ErrorActionPreference = 'Stop'
Import-Module -Name '$($ModuleManifest.Replace("'", "''"))' -Force -ErrorAction Stop
Set-Location -LiteralPath '$($ProjectDirectory.Replace("'", "''"))'
Invoke-MDKTest
"@

        $Output = @(& pwsh -NoProfile -NonInteractive -Command $Command 2>&1)
        $LASTEXITCODE | Should -Not -Be 0
        ($Output | Out-String) | Should -Match $ExpectedError
    }

    It 'runs tests in the caller session state across multiple targets' {
        $Sandbox = Join-Path -Path $TestDrive -ChildPath 'scope-sandbox'
        @'
{
    "isRoot": true,
    "Projects": [
        { "Name": "First", "ConfigPath": "First/pester.json" },
        { "Name": "Second", "ConfigPath": "Second/pester.json" }
    ]
}
'@ | Set-Content -Path (New-Item -Path (Join-Path $Sandbox 'pester.json') -Force)
        'function Get-ScopeProbe { 1 }' |
            Set-Content -Path (New-Item -Path (Join-Path $Sandbox 'ScopeProbe/ScopeProbe.psm1') -Force)

        foreach ($ProjectName in 'First', 'Second') {
            '{ "Run": { "Path": ["Tests"] } }' |
                Set-Content -Path (New-Item -Path (Join-Path $Sandbox "$ProjectName/pester.json") -Force)
            @'
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../ScopeProbe/ScopeProbe.psm1') -Force
    function Test-LocalProbe { }
}
AfterAll { Remove-Module ScopeProbe -ErrorAction SilentlyContinue }
Describe 'Scope' {
    It 'defines test functions outside ModuleDevKit' {
        (Get-Command Test-LocalProbe).ModuleName | Should -Not -Be 'ModuleDevKit'
    }
    It 'resolves the imported module from InModuleScope' {
        InModuleScope ScopeProbe { Get-Module ScopeProbe } | Should -Not -BeNullOrEmpty
    }
}
'@ | Set-Content -Path (New-Item -Path (Join-Path $Sandbox "$ProjectName/Tests/Scope.Tests.ps1") -Force)
        }

        $Command = @"
Import-Module -Name '$($ModuleManifest.Replace("'", "''"))' -Force -ErrorAction Stop
Set-Location -LiteralPath '$($Sandbox.Replace("'", "''"))'
Invoke-MDKTest -Project '*' -ListTags
Invoke-MDKTest -Project '*' -ExitOnError
"@

        $Output = @(& pwsh -NoProfile -NonInteractive -Command $Command 2>&1)
        $LASTEXITCODE | Should -Be 0 -Because ($Output | Out-String)
        @($Output | Where-Object { "$_" -match 'Tests Passed: 2, Failed: 0' }).Count | Should -Be 2
    }
}