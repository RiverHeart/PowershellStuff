using namespace System.IO

<#
.SYNOPSIS
    Builds Pester configurations from the repository's test targets.

.DESCRIPTION
    Resolves selected projects, suites, paths, filters, and optional coverage
    without invoking Pester. Each output object identifies a target and exposes
    its Pester configuration through the Configuration property.

.PARAMETER Project
    Optional configured project name.

.PARAMETER TestSuite
    Optional configured suite name.

.PARAMETER Path
    Test paths overriding the selected targets' configured paths. Relative paths
    are resolved from each target's configuration directory.

.PARAMETER Tag
    Optional tags overriding each target's configured include tags.

.PARAMETER ExcludeTag
    Optional tags overriding each target's configured exclude tags.

.PARAMETER DetailedOutput
    Enables detailed Pester output.

.PARAMETER CoverageMode
    Enables coverage using each target's coverage configuration when set to Full.

.EXAMPLE
    Build the Nitpick configuration and run it in the current scope.

    $Target = New-MDKTestConfiguration -Project Nitpick
    $Result = Invoke-Pester -Configuration $Target.Configuration
#>
function New-MDKTestConfiguration {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string] $Project,

        [Alias('Suite')]
        [ValidateNotNullOrEmpty()]
        [string] $TestSuite,

        [ValidateNotNullOrEmpty()]
        [string[]] $Path,

        [string[]] $Tag,
        [string[]] $ExcludeTag,
        [switch] $DetailedOutput,

        [ValidateSet('None', 'Full')]
        [string] $CoverageMode = 'None'
    )

    $RepositoryRoot = Get-RepositoryRoot -StartDirectories @((Get-Location).Path, $PSScriptRoot)
    if ($null -eq $RepositoryRoot) {
        throw 'Could not locate repository root. Add a pester.json file with isRoot=true or ensure .git exists.'
    }

    $RootConfigPath = Join-Path $RepositoryRoot 'pester.json'
    $RootConfig = Read-JsonFile -Path $RootConfigPath -Description 'Root test config'
    if ((($RootConfig.PSObject.Properties.Name -contains 'isRoot') -and [bool] $RootConfig.isRoot) -or
        ($RootConfig.PSObject.Properties.Name -contains 'Projects')
    ) {
        Test-RootManifest -RootConfig $RootConfig -Path $RootConfigPath
    }

    $Targets = @(Get-MDKTestTargets -RootConfig $RootConfig -RootConfigPath $RootConfigPath |
        Where-Object {
            ([string]::IsNullOrWhiteSpace($Project) -or $_.ProjectName -eq $Project) -and
            ([string]::IsNullOrWhiteSpace($TestSuite) -or $_.TestSuiteName -eq $TestSuite)
        })

    if ($Targets.Count -eq 0) {
        throw "No test target matches project '$Project' and test suite '$TestSuite'."
    }

    foreach ($Target in $Targets) {
        $SuiteConfig = $Target.Config
        $RequestedPaths = if ($null -ne $Path -and $Path.Count -gt 0) {
            foreach ($Entry in $Path) {
                $LiteralCandidate = if ([Path]::IsPathRooted($Entry)) {
                    $Entry
                } else {
                    Join-Path $Target.BaseDirectory $Entry
                }
                if (Test-Path -LiteralPath $LiteralCandidate) {
                    Write-Output $Entry
                } else {
                    $Entry -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
                }
            }
        } else {
            @($SuiteConfig.Run.Path)
        }

        $ResolvedPaths = foreach ($PathEntry in $RequestedPaths) {
            $Candidate = if ([Path]::IsPathRooted($PathEntry)) {
                $PathEntry
            } else {
                Join-Path $Target.BaseDirectory $PathEntry
            }
            $Resolved = Resolve-Path -Path $Candidate -ErrorAction SilentlyContinue
            if ($null -eq $Resolved) {
                throw "Suite path was not found: $PathEntry (from $($Target.ConfigPath))"
            }
            Write-Output $Resolved.Path
        }

        $Configuration = [PesterConfiguration]::Default
        $Configuration.Run.Path = @($ResolvedPaths)
        $Configuration.Run.PassThru = $true
        $Configuration.Output.Verbosity = if ($DetailedOutput) {
            'Detailed'
        } elseif ($SuiteConfig.Output.Verbosity) {
            [string] $SuiteConfig.Output.Verbosity
        } else {
            'None'
        }

        $IncludeTags = if ($null -ne $Tag -and $Tag.Count -gt 0) { $Tag } else { @($SuiteConfig.Filter.Tag) }
        if ($IncludeTags.Count -gt 0) {
            $Configuration.Filter.Tag = @($IncludeTags)
        }
        $ExcludeTags = if ($null -ne $ExcludeTag -and $ExcludeTag.Count -gt 0) { $ExcludeTag } else { @($SuiteConfig.Filter.ExcludeTag) }
        if ($ExcludeTags.Count -gt 0) {
            $Configuration.Filter.ExcludeTag = @($ExcludeTags)
        }

        if ($CoverageMode -eq 'Full') {
            if ($null -eq $SuiteConfig.Coverage) {
                throw "Test target '$($Target.ProjectName)' does not define Coverage configuration."
            }
            $CoveragePaths = @($SuiteConfig.Coverage.Path | ForEach-Object {
                if ([Path]::IsPathRooted($_)) { $_ } else { Join-Path $Target.BaseDirectory $_ }
            })
            if ($CoveragePaths.Count -eq 0) {
                throw "Test target '$($Target.ProjectName)' must define at least one Coverage.Path entry."
            }
            $CoverageSuite = if ($Target.TestSuiteName) { $Target.TestSuiteName } else { $Target.ProjectName }
            $Configuration.CodeCoverage.Enabled = $true
            $Configuration.CodeCoverage.Path = $CoveragePaths
            $Configuration.CodeCoverage.OutputPath = Resolve-CoverageOutputPath `
                -SuiteConfig $SuiteConfig `
                -RepositoryRoot $RepositoryRoot `
                -ProjectName $Target.ProjectName `
                -TestSuite $CoverageSuite
            $Configuration.CodeCoverage.UseBreakpoints = $false
            foreach ($Option in @(
                'CoveragePercentTarget', 'ExcludeTests', 'OutputEncoding', 'OutputFormat',
                'RecursePaths', 'SingleHitBreakpoints', 'UseBreakpoints'
            )) {
                if ($SuiteConfig.Coverage.PSObject.Properties.Name -contains $Option) {
                    $Value = $SuiteConfig.Coverage.$Option
                    if ($Option -eq 'CoveragePercentTarget' -and $Value -is [long]) {
                        $Value = [decimal] $Value
                    }
                    $Configuration.CodeCoverage.$Option = $Value
                }
            }
        }

        Write-Output ([pscustomobject] @{
            ProjectName = $Target.ProjectName
            TestSuiteName = $Target.TestSuiteName
            ConfigPath = $Target.ConfigPath
            RepositoryRoot = $RepositoryRoot
            Configuration = $Configuration
        })
    }
}
