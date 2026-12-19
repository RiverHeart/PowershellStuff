BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    $PreviousQuietWhatIf = $env:WHATIF__QUIET
    $env:WHATIF__QUIET = $true
}

AfterAll {
    $env:WHATIF__QUIET = $PreviousQuietWhatIf
}

Describe 'New-NitpickModuleStub' {
    It 'allows a discovered module to import Utility as a module' {
        $ModulePath = Join-Path $TestDrive 'NitpickRunspaceFixture.psm1'
        @'
$Utility = Import-Module Microsoft.PowerShell.Utility -PassThru -ErrorAction Stop
if ($null -eq $Utility) { throw 'Utility did not return a module object.' }
function Get-NitpickRunspaceFixture { return 'Ready' }
Export-ModuleMember -Function Get-NitpickRunspaceFixture
'@ | Set-Content -LiteralPath $ModulePath -Encoding UTF8
        $Path = Join-Path $TestDrive 'runspace.json'

        $null = New-NitpickModuleStub -Name $ModulePath -Path $Path -ErrorAction Stop
        $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Snapshots | Should -HaveCount 1
        $Snapshots[0].Name | Should -Be 'Get-NitpickRunspaceFixture'
    }

    It 'writes a small, reviewable stub for the fixture module' {
        $FixtureDirectory = Join-Path $PSScriptRoot '..\..\Fixtures'
        $OriginalModulePath = $env:PSModulePath

        try {
            $env:PSModulePath = $FixtureDirectory + [System.IO.Path]::PathSeparator + $OriginalModulePath
            $Path = Join-Path $TestDrive 'fixture.json'
            $null = New-NitpickModuleStub -Name NitpickStubFixture -Path $Path
            $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })

            $Snapshots | Should -HaveCount 3
            $Greeting = $Snapshots | Where-Object { $_.Name -eq 'Get-NitpickFixtureGreeting' }
            $Greeting.Parameters | Should -HaveCount 1
            $Greeting.Parameters[0].Name | Should -Be 'Name'
            $Greeting.Parameters[0].Aliases | Should -Contain 'Who'
            $Greeting.Parameters[0].ValidateSet | Should -Contain 'World'
            $Greeting.IsAdvancedFunction | Should -BeFalse
            $Greeting.HasDynamicParameterBlock | Should -BeFalse
            $Status = $Snapshots | Where-Object { $_.Name -eq 'Get-NitpickFixtureStatus' }
            $Status | Should -Not -BeNullOrEmpty
            $Status.IsAdvancedFunction | Should -BeTrue
            $Status.HasDynamicParameterBlock | Should -BeFalse
            $Dynamic = $Snapshots | Where-Object { $_.Name -eq 'Get-NitpickFixtureDynamic' }
            $Dynamic.IsAdvancedFunction | Should -BeTrue
            $Dynamic.HasDynamicParameterBlock | Should -BeTrue
            $Dynamic.Parameters.Name | Should -Not -Contain 'Detail'
        } finally {
            $env:PSModulePath = $OriginalModulePath
        }
    }

    It 'provides a bindable dynamic parameter in the fixture module' {
        $ModulePath = (Resolve-Path (Join-Path $PSScriptRoot `
            '..\..\Fixtures\NitpickStubFixture\NitpickStubFixture.psm1')).Path
        $Module = Import-Module -Name $ModulePath -PassThru -ErrorAction Stop

        try {
            NitpickStubFixture\Get-NitpickFixtureDynamic -Detail 'Example' | Should -BeExactly 'Example'
        } finally {
            Remove-Module -ModuleInfo $Module -ErrorAction Stop
        }
    }

    It 'recognizes dynamic blocks in generated function scriptblocks' {
        $ModulePath = Join-Path $TestDrive 'NitpickGeneratedDynamic.psm1'
        @'
Set-Item Function:\Get-GeneratedDynamic ([scriptblock]::Create(
    '[CmdletBinding()] param() dynamicparam { [System.Management.Automation.RuntimeDefinedParameterDictionary]::new() }'
))
Export-ModuleMember -Function Get-GeneratedDynamic
'@ | Set-Content -LiteralPath $ModulePath -Encoding UTF8
        $Path = Join-Path $TestDrive 'generated-dynamic.json'

        $null = New-NitpickModuleStub -Name $ModulePath -Path $Path -ErrorAction Stop
        $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Snapshots | Should -HaveCount 1
        $Snapshots[0].File | Should -BeNullOrEmpty
        $Snapshots[0].IsAdvancedFunction | Should -BeTrue
        $Snapshots[0].HasDynamicParameterBlock | Should -BeTrue
    }

    It 'rejects malformed <Field> capability metadata' -ForEach @(
        @{ Field = 'IsAdvancedFunction' }
        @{ Field = 'HasDynamicParameterBlock' }
    ) {
        $Record = @{
            Name = 'Get-Example'; ModuleName = 'Example'; CommandType = 'Function'
            Aliases = @(); Parameters = @()
        }
        $Record[$Field] = 'true'
        $Path = Join-Path $TestDrive "$Field-invalid.json"
        $Json = ConvertTo-Json -InputObject @($Record) -Depth 10
        [System.IO.File]::WriteAllText($Path, $Json)

        InModuleScope Nitpick -Parameters @{ Path = $Path; Field = $Field } {
            { Read-NitpickModuleStub -Path $Path } | Should -Throw "*'$Field'*"
        }
    }

    It 'generates a stub from an absolute module file outside PSModulePath' {
        $ModulePath = (Resolve-Path (Join-Path $PSScriptRoot `
            '..\..\Fixtures\NitpickStubFixture\NitpickStubFixture.psm1')).Path
        $Path = Join-Path $TestDrive 'absolute-module.json'

        $null = New-NitpickModuleStub -Name $ModulePath -Path $Path -ErrorAction Stop
        $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })

        $Snapshots | Should -HaveCount 3
        @($Snapshots | Where-Object ModuleName -ne 'NitpickStubFixture') | Should -HaveCount 0
        $Snapshots.Name | Should -Contain 'Get-NitpickFixtureGreeting'
        $Snapshots.Name | Should -Contain 'Get-NitpickFixtureStatus'
        $Snapshots.Name | Should -Contain 'Get-NitpickFixtureDynamic'
    }

    It 'resolves a relative manifest path from the caller location' {
        $FixturePath = (Resolve-Path (Join-Path $PSScriptRoot `
            '..\..\Fixtures\NitpickStubFixture\NitpickStubFixture.psm1')).Path
        $ModuleDirectory = Join-Path $TestDrive 'RelativeStubFixture'
        $null = New-Item -ItemType Directory -Path $ModuleDirectory
        Copy-Item -LiteralPath $FixturePath -Destination (Join-Path $ModuleDirectory 'RelativeStubFixture.psm1')
        $Manifest = Join-Path $ModuleDirectory 'RelativeStubFixture.psd1'
        New-ModuleManifest -Path $Manifest -RootModule 'RelativeStubFixture.psm1' -ModuleVersion '1.2.3'
        $Path = Join-Path $TestDrive 'relative-manifest.json'
        $OriginalLocation = Get-Location

        try {
            Set-Location -LiteralPath $TestDrive
            $null = New-NitpickModuleStub -Name '.\RelativeStubFixture\RelativeStubFixture.psd1' `
                -Path $Path -ErrorAction Stop
        } finally {
            Set-Location -LiteralPath $OriginalLocation
        }

        $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Snapshots | Should -HaveCount 3
        $Snapshots[0].ModuleName | Should -Be 'RelativeStubFixture'
        $Snapshots[0].ModuleVersion | Should -Be '1.2.3'
    }

    It 'attributes nested exports to the module being stubbed' {
        $ModuleName = 'NitpickNestedStubFixture'
        $ModuleDirectory = Join-Path $TestDrive $ModuleName
        $null = New-Item -ItemType Directory -Path $ModuleDirectory
        $NestedPath = Join-Path $ModuleDirectory 'Nested.psm1'
        @'
function Get-NestedFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Name)
}
Set-Alias gnestedfixture Get-NestedFixture
Export-ModuleMember -Function Get-NestedFixture -Alias gnestedfixture
'@ | Set-Content -LiteralPath $NestedPath -Encoding UTF8
        $Manifest = Join-Path $ModuleDirectory "$ModuleName.psd1"
        New-ModuleManifest -Path $Manifest -ModuleVersion '1.2.3' -NestedModules 'Nested.psm1' `
            -FunctionsToExport 'Get-NestedFixture' -AliasesToExport 'gnestedfixture'
        $OriginalModulePath = $env:PSModulePath

        try {
            $env:PSModulePath = $TestDrive + [System.IO.Path]::PathSeparator + $OriginalModulePath
            $Path = Join-Path $TestDrive 'nested.json'
            $null = New-NitpickModuleStub -Name $Manifest -Path $Path -ErrorAction Stop
            $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })

            $Snapshots | Should -HaveCount 1
            $Snapshots[0].Name | Should -Be 'Get-NestedFixture'
            $Snapshots[0].ModuleName | Should -Be $ModuleName
            $Snapshots[0].ModuleVersion | Should -Be '1.2.3'
            $Snapshots[0].File | Should -Be $NestedPath
            $Snapshots[0].Aliases | Should -Contain 'gnestedfixture'

            $Cached = Update-NitpickModuleStub -Name $ModuleName `
                -CacheDirectory (Join-Path $TestDrive 'nested-cache') -ErrorAction Stop
            $Config = @{ Rules = @{ 'Nitpick/InvalidCommandInvocation' = @{ StubPath = $Cached.FullName } } }
            $Arguments = @{
                IncludeRule = 'Nitpick/InvalidCommandInvocation'
                ConfigData = $Config
                Output = 'Object'
                NoSummary = $true
            }
            @(Start-Nitpicking -Script "$ModuleName\Get-NestedFixture" @Arguments) | Should -HaveCount 1
            @(Start-Nitpicking -Script "$ModuleName\Get-NestedFixture -Name Example" @Arguments) | Should -HaveCount 0
        } finally {
            $env:PSModulePath = $OriginalModulePath
        }
    }

    It 'writes core cmdlet snapshots with command and parameter-set metadata' {
        $Path = Join-Path $TestDrive 'core.json'
        $File = New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path $Path
        $File.FullName | Should -Be $Path

        $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Command = $Snapshots | Where-Object { $_.Name -eq 'Get-Command' }
        $Command | Should -Not -BeNullOrEmpty
        $Command.CommandType | Should -Be 'Cmdlet'
        $Command.ModuleName | Should -Be 'Microsoft.PowerShell.Core'
        $Command.IsAdvancedFunction | Should -Be $null
        $Command.HasDynamicParameterBlock | Should -Be $null
        $Command.StartLine | Should -BeNullOrEmpty
        $Command.Aliases | Should -Contain 'gcm'

        $Parameter = $Command.Parameters | Where-Object { $_.Name -eq 'Name' }
        $Native = Get-Command -Name Get-Command
        $ExpectedParameters = @($Native.Parameters.GetEnumerator() | Where-Object { -not $_.Value.IsDynamic })
        $Command.Parameters | Should -HaveCount $ExpectedParameters.Count
        $Parameter.TypeName | Should -Be 'System.String[]'
        $Parameter.ValidateSet | Should -Be $null
        $Parameter.ValidateSetIgnoreCase | Should -Be $null
        $Binding = $Parameter.ParameterSets | Where-Object { $_.ParameterSetName -eq 'AllCommandSet' }
        $Binding.Position | Should -Be 0
        $Binding.ValueFromPipeline | Should -BeTrue
        $Binding.IsMandatory | Should -BeFalse

        $NamedOnly = $Command.Parameters | Where-Object { $_.Name -eq 'All' }
        $NamedOnly.ParameterSets[0].Position | Should -Be $null

        $HelpCommand = $Snapshots | Where-Object { $_.Name -eq 'Get-Help' }
        $Category = $HelpCommand.Parameters | Where-Object { $_.Name -eq 'Category' }
        $Category.ValidateSet | Should -Contain 'Cmdlet'
        $Category.ValidateSetIgnoreCase | Should -BeTrue
    }

    It 'protects existing files unless Force is specified' {
        $Path = Join-Path $TestDrive 'existing.json'
        Set-Content -LiteralPath $Path -Value 'original'
        { New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path $Path -ErrorAction Stop } |
            Should -Throw '*already exists*'
        (Get-Content -LiteralPath $Path -Raw).Trim() | Should -BeExactly 'original'

        $null = New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path $Path -Force
        @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ }).Count |
            Should -BeGreaterThan 1
    }

    It 'does not discover or create files under WhatIf' {
        $Path = Join-Path $TestDrive 'whatif.json'
        New-NitpickModuleStub -Name MissingNitpickModule -Path $Path -WhatIf 6>&1 | Out-Null
        Test-Path -LiteralPath $Path | Should -BeFalse
    }

    It 'captures exported function metadata and source locations without changing the caller session' {
        $ModuleName = 'NitpickStubIsolationFixture'
        $ModuleDirectory = Join-Path $TestDrive $ModuleName
        $null = New-Item -ItemType Directory -Path $ModuleDirectory
        $ModulePath = Join-Path $ModuleDirectory "$ModuleName.psm1"
        $FunctionPath = Join-Path $ModuleDirectory 'Write-Foo.ps1'
        @'
function Write-Foo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [Alias('Thing')]
        [ValidateSet('One', 'Two')]
        [string] $Name
    )
}
'@ | Set-Content -LiteralPath $FunctionPath -Encoding UTF8
        @'
$global:NitpickStubIsolationFixtureLoaded = $true
. (Join-Path $PSScriptRoot 'Write-Foo.ps1')
Set-Item Function:\Write-Generated ([scriptblock]::Create('param([string] $Value)'))
function Write-Unparameterized { 'Hello' }
Set-Alias wf Write-Foo
Set-Alias wfqualified 'NitpickStubIsolationFixture\Write-Foo'
Export-ModuleMember -Function Write-Foo, Write-Generated, Write-Unparameterized -Alias wf, wfqualified
'@ | Set-Content -LiteralPath $ModulePath -Encoding UTF8

        $OriginalModulePath = $env:PSModulePath
        try {
            $env:PSModulePath = $TestDrive + [System.IO.Path]::PathSeparator + $OriginalModulePath
            $Path = Join-Path $TestDrive 'isolated.json'
            $null = New-NitpickModuleStub -Name $ModuleName -Path $Path
            $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })

            $Command = $Snapshots | Where-Object { $_.Name -eq 'Write-Foo' }
            $Command.CommandType | Should -Be 'Function'
            $Command.ModuleName | Should -Be $ModuleName
            $Command.File | Should -Be $FunctionPath
            $Command.StartLine | Should -Be 1
            $Command.Aliases | Should -Contain 'wf'
            $Command.Aliases | Should -Contain 'wfqualified'

            $Parameter = $Command.Parameters | Where-Object { $_.Name -eq 'Name' }
            $Parameter.TypeName | Should -Be 'System.String'
            $Parameter.Aliases | Should -Contain 'Thing'
            $Parameter.ValidateSet | Should -Contain 'One'
            $Parameter.ParameterSets[0].IsMandatory | Should -BeTrue

            $Generated = $Snapshots | Where-Object { $_.Name -eq 'Write-Generated' }
            $Generated.File | Should -BeNullOrEmpty
            $Generated.StartLine | Should -BeNullOrEmpty
            $Generated.IsAdvancedFunction | Should -BeFalse
            $Generated.HasDynamicParameterBlock | Should -BeFalse

            $Unparameterized = $Snapshots | Where-Object { $_.Name -eq 'Write-Unparameterized' }
            $Unparameterized.File | Should -Be $ModulePath
            $Unparameterized.StartLine | Should -Be 4

            $Config = @{ Rules = @{ 'Nitpick/InvalidCommandInvocation' = @{ StubPath = $Path } } }
            $Arguments = @{
                IncludeRule = 'Nitpick/InvalidCommandInvocation'
                ConfigData = $Config
                Output = 'Object'
                NoSummary = $true
            }

            @(Start-Nitpicking -Script 'wf' @Arguments) | Should -HaveCount 1
            @(Start-Nitpicking -Script "Write-Foo -Name One" @Arguments) | Should -HaveCount 0
            Get-Module -Name $ModuleName | Should -BeNullOrEmpty
            Get-Variable -Name NitpickStubIsolationFixtureLoaded -Scope Global -ErrorAction SilentlyContinue |
                Should -BeNullOrEmpty
        } finally {
            $env:PSModulePath = $OriginalModulePath
        }
    }

    It 'does not capture an alias resolving to the same command name in another module' {
        InModuleScope Nitpick {
            Mock Import-Module {
                $Command = [pscustomobject]@{
                    Name = 'Write-Foo'
                    ModuleName = 'Example'
                    CommandType = [System.Management.Automation.CommandTypes]::Function
                    Version = [version] '1.0'
                    ScriptBlock = { param() }
                    Parameters = @{}
                    ParameterSets = @()
                    DefaultParameterSet = ''
                }
                return [pscustomobject]@{
                    Name = 'Example'
                    Version = [version] '1.0'
                    ExportedCommands = @{ 'Write-Foo' = $Command }
                }
            }
            Mock Get-Alias {
                foreach ($Module in 'Example', 'Other') {
                    Write-Output ([pscustomobject]@{
                        Name = "alias$Module"
                        Definition = 'Write-Foo'
                        ResolvedCommand = [pscustomobject]@{
                            Name = 'Write-Foo'
                            ModuleName = $Module
                            CommandType = [System.Management.Automation.CommandTypes]::Function
                        }
                    })
                }
            }

            $Metadata = Get-NitpickModuleMetadata -Name Example
            $Metadata.Aliases | Should -Contain 'aliasExample'
            $Metadata.Aliases | Should -Not -Contain 'aliasOther'
        }
    }

    It 'writes snapshots for another binary module' {
        $Path = Join-Path $TestDrive 'utility.json'
        $null = New-NitpickModuleStub -Name Microsoft.PowerShell.Utility -Path $Path
        $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        @($Snapshots | Where-Object { $_.Name -eq 'Get-Random' }) | Should -HaveCount 1
    }

    It 'rejects a module without exported functions or cmdlets' {
        $ModuleName = 'NitpickEmptyCommandFixture'
        $ModuleDirectory = Join-Path $TestDrive $ModuleName
        $null = New-Item -ItemType Directory -Path $ModuleDirectory
        'Export-ModuleMember -Function @()' |
            Set-Content `
                -LiteralPath (Join-Path $ModuleDirectory "$ModuleName.psm1") `
                -Encoding UTF8

        $OriginalModulePath = $env:PSModulePath

        try {
            $env:PSModulePath = $TestDrive + [System.IO.Path]::PathSeparator + $OriginalModulePath
            $Path = Join-Path $TestDrive 'empty.json'
            { New-NitpickModuleStub -Name $ModuleName -Path $Path } |
                Should -Throw '*does not expose any discoverable cmdlets or functions*'
            Test-Path -LiteralPath $Path | Should -BeFalse
        } finally {
            $env:PSModulePath = $OriginalModulePath
        }
    }

    It 'uses the loaded Nitpick dependencies when they are not on PSModulePath' {
        $OriginalModulePath = $env:PSModulePath
        try {
            $env:PSModulePath = Join-Path $PSHOME 'Modules'
            $Path = Join-Path $TestDrive 'dependency.json'
            $File = New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path $Path
            $File.FullName | Should -Be $Path
        } finally {
            $env:PSModulePath = $OriginalModulePath
        }
    }

    It 'surfaces an unknown module without creating an output file' {
        $Path = Join-Path $TestDrive 'missing.json'
        { New-NitpickModuleStub -Name MissingNitpickModule -Path $Path } | Should -Throw
        Test-Path -LiteralPath $Path | Should -BeFalse
    }

    It 'preserves existing output if discovery fails with Force' {
        $Path = Join-Path $TestDrive 'failed-replacement.json'
        Set-Content -LiteralPath $Path -Value 'original'
        { New-NitpickModuleStub -Name MissingNitpickModule -Path $Path -Force } | Should -Throw
        (Get-Content -LiteralPath $Path -Raw).Trim() | Should -BeExactly 'original'
    }

    It 'rejects wildcard module names' {
        $Path = Join-Path $TestDrive 'wildcard.json'
        { New-NitpickModuleStub -Name 'Microsoft.PowerShell.*' -Path $Path } | Should -Throw '*exact module name*'
        Test-Path -LiteralPath $Path | Should -BeFalse
    }
}
