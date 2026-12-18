BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    $PreviousQuietWhatIf = $env:WHATIF__QUIET
    $env:WHATIF__QUIET = $true
}

AfterAll {
    $env:WHATIF__QUIET = $PreviousQuietWhatIf
}

Describe 'New-NitpickModuleStub' {
    It 'writes core cmdlet snapshots with command and parameter-set metadata' {
        $Path = Join-Path $TestDrive 'core.json'
        $File = New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path $Path
        $File.FullName | Should -Be $Path

        $Snapshots = @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Command = $Snapshots | Where-Object { $_.Name -eq 'Get-Command' }
        $Command | Should -Not -BeNullOrEmpty
        $Command.CommandType | Should -Be 'Cmdlet'
        $Command.ModuleName | Should -Be 'Microsoft.PowerShell.Core'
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
            Mock Import-Module {}
            Mock Get-Command {
                return [pscustomobject]@{
                    Name = 'Write-Foo'
                    ModuleName = 'Example'
                    CommandType = [System.Management.Automation.CommandTypes]::Function
                    Version = [version] '1.0'
                    ScriptBlock = { param() }
                    Parameters = @{}
                    ParameterSets = @()
                    DefaultParameterSet = ''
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
