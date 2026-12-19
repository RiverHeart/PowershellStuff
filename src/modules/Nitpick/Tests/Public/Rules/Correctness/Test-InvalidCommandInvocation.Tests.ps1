using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    $script:CoreStub = Join-Path $TestDrive 'core.json'
    $null = New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path $script:CoreStub

    $script:FixtureStub = Join-Path $TestDrive 'fixture.json'
    $Fixture = @(
        @{
            Name = 'Test-Example'; ModuleName = 'Example'; CommandType = 'Cmdlet'; Aliases = @('te')
            Parameters = @(
                @{
                    Name = 'First'; TypeName = 'System.String'; Aliases = @('Z')
                    ParameterSets = @(@{ ParameterSetName = 'Alpha'; IsMandatory = $true })
                }
                @{
                    Name = 'Other'; TypeName = 'System.String'; Aliases = @()
                    ParameterSets = @(@{ ParameterSetName = 'Beta'; IsMandatory = $true })
                }
                @{
                    Name = 'Common'; TypeName = 'System.String'; Aliases = @()
                    ParameterSets = @(
                        @{ ParameterSetName = 'Alpha'; IsMandatory = $true }
                        @{ ParameterSetName = 'Beta'; IsMandatory = $true }
                    )
                }
                @{
                    Name = 'Flag'; TypeName = 'System.Management.Automation.SwitchParameter'; Aliases = @()
                    ParameterSets = @(
                        @{ ParameterSetName = 'Alpha'; IsMandatory = $false }
                        @{ ParameterSetName = 'Beta'; IsMandatory = $false }
                    )
                }
            )
        }
    )
    $Json = ConvertTo-Json -InputObject $Fixture -Depth 10
    [System.IO.File]::WriteAllText($script:FixtureStub, $Json)

    $script:FunctionStub = Join-Path $TestDrive 'functions.json'
    $FixtureModule = Join-Path $PSScriptRoot '..\..\..\Fixtures\NitpickStubFixture\NitpickStubFixture.psm1'
    $null = New-NitpickModuleStub -Name $FixtureModule -Path $script:FunctionStub -ErrorAction Stop

    <#
    .SYNOPSIS
        Parses a source fixture and invokes the command invocation producer.
    .PARAMETER Source
        PowerShell source to inspect.
    .PARAMETER StubPath
        Metadata stub to use.
    .PARAMETER Recurse
        Whether to inspect nested scriptblocks.
    .EXAMPLE
        Invoke-InvalidCommandRule -Source 'Test-Example'

        Reports a missing mandatory parameter using the test fixture.
    #>
    function Invoke-InvalidCommandRule {
        param(
            [string] $Source,
            [string] $StubPath = $script:FixtureStub,
            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty
        Test-InvalidCommandInvocation -ScriptBlockAst $Ast -Context @{
            RuleSettings = @{ StubPath = $StubPath }
            RuleBehavior = @{ SearchNestedScriptBlocks = $Recurse }
        }
    }
}

Describe 'Test-InvalidCommandInvocation' {
    It 'reports <Source>' -ForEach @(
        @{ Source = 'Test-Example' }
        @{ Source = 'te' }
        @{ Source = 'Example\Test-Example -Flag' }
        @{ Source = 'Test-Example -First value' }
        @{ Source = 'Test-Example -Z:value' }
        @{ Source = 'Test-Example -Flag:$false' }
        @{ Source = 'Test-Example value' }
        @{ Source = 'Test-Example | Out-Null' }
    ) {
        $Findings = @(Invoke-InvalidCommandRule -Source $Source)
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/InvalidCommandInvocation'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report <Source>' -ForEach @(
        @{ Source = 'Test-Example -First value -Common value' }
        @{ Source = 'Test-Example -Fi value -Com value' }
        @{ Source = 'Test-Example -Other value -Common value' }
        @{ Source = 'Test-Example value another' }
        @{ Source = 'Test-Example @arguments' }
        @{ Source = '1 | Test-Example' }
        @{ Source = 'Test-Example --% one two three' }
        @{ Source = 'Test-Example -Unknown value' }
        @{ Source = 'Test-Example -F' }
        @{ Source = 'Test-Example -First value -Other value' }
        @{ Source = 'Test-Example -First -Common value' }
        @{ Source = 'function Test-Example {}; Test-Example' }
        @{ Source = 'Set-Alias te Write-Output; te' }
        @{ Source = 'Set-Item Alias:te Write-Output; te' }
        @{ Source = 'New-Item -Path Alias:\te -Value Write-Output; te' }
        @{ Source = 'Set-Item Alias:* Write-Output; Test-Example' }
        @{ Source = 'Set-Alias $name Write-Output; Test-Example' }
        @{ Source = 'Unrelated-Command' }
    ) {
        @(Invoke-InvalidCommandRule -Source $Source) | Should -HaveCount 0
    }

    It 'reports an unknown named parameter in <Source>' -ForEach @(
        @{ Source = 'Get-NitpickFixtureStatus -Bogus value' }
        @{ Source = 'Get-NitpickFixtureStatus -Debug -Bogus' }
        @{ Source = 'NitpickStubFixture\Get-NitpickFixtureStatus -Bogus:value' }
    ) {
        $Findings = @(Invoke-InvalidCommandRule -Source $Source -StubPath $script:FunctionStub)
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/InvalidCommandInvocation'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].Message | Should -Match 'Bogus.*configured stub'
        $Findings[0].ViolationExtent.Text | Should -Match '^-Bogus'
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report an unknown parameter for <Source>' -ForEach @(
        @{ Source = 'Get-NitpickFixtureStatus -ErrorAction Stop' }
        @{ Source = 'Get-NitpickFixtureStatus -EA Stop' }
        @{ Source = 'Get-NitpickFixtureStatus -ErrorA Stop' }
        @{ Source = 'Get-NitpickFixtureStatus -Error Stop' }
        @{ Source = 'Get-NitpickFixtureStatus -ErrorAction -Bogus' }
        @{ Source = 'Get-NitpickFixtureStatus -Bogus @arguments' }
        @{ Source = 'Get-NitpickFixtureStatus @arguments -Bogus' }
        @{ Source = '1 | Get-NitpickFixtureStatus -Bogus' }
        @{ Source = 'Get-NitpickFixtureStatus --% -Bogus' }
        @{ Source = 'Get-NitpickFixtureStatus -- -Bogus' }
        @{ Source = 'Get-NitpickFixtureGreeting -Bogus value' }
        @{ Source = 'Get-NitpickFixtureDynamic -Detail value' }
        @{ Source = 'Get-NitpickFixtureDynamic -Bogus value' }
        @{ Source = 'function Get-NitpickFixtureStatus {}; Get-NitpickFixtureStatus -Bogus' }
    ) {
        @(Invoke-InvalidCommandRule -Source $Source -StubPath $script:FunctionStub) | Should -HaveCount 0
    }

    It 'does not report unknown parameters for cmdlets or older stubs' {
        @(Invoke-InvalidCommandRule -Source 'Get-Command -Bogus' -StubPath $script:CoreStub) |
            Should -HaveCount 0
        @(Invoke-InvalidCommandRule -Source 'Test-Example -Unknown value') | Should -HaveCount 0
    }

    It 'does not report unknown parameters when remaining-arguments metadata is <Case>' -ForEach @(
        @{ Case = 'true'; Value = $true }
        @{ Case = 'unknown'; Value = $null }
        @{ Case = 'not a boolean'; Value = 'false' }
    ) {
        $Records = @(Get-Content -LiteralPath $script:FunctionStub -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Status = $Records | Where-Object Name -eq 'Get-NitpickFixtureStatus'
        $Status.Parameters[0].ParameterSets[0].ValueFromRemainingArguments = $Value
        $Path = Join-Path $TestDrive "remaining-$Case.json"
        [System.IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Records -Depth 10))

        @(Invoke-InvalidCommandRule -Source 'Get-NitpickFixtureStatus -Bogus' -StubPath $Path) |
            Should -HaveCount 0
    }

    It 'does not report unknown parameters for a real remaining-arguments function' {
        $ModulePath = Join-Path $TestDrive 'NitpickRemainingFixture.psm1'
        @'
function Get-RemainingFixture {
    [CmdletBinding()]
    param([Parameter(ValueFromRemainingArguments)] [object[]] $Remaining)
}
Export-ModuleMember -Function Get-RemainingFixture
'@ | Set-Content -LiteralPath $ModulePath -Encoding UTF8
        $Path = Join-Path $TestDrive 'remaining-real.json'
        $null = New-NitpickModuleStub -Name $ModulePath -Path $Path -ErrorAction Stop

        @(Invoke-InvalidCommandRule -Source 'Get-RemainingFixture -Bogus value' -StubPath $Path) |
            Should -HaveCount 0
    }

    It 'does not report unknown parameters when a function capability is unknown' {
        $Records = @(Get-Content -LiteralPath $script:FunctionStub -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Status = $Records | Where-Object Name -eq 'Get-NitpickFixtureStatus'
        $Status.HasDynamicParameterBlock = $null
        $Path = Join-Path $TestDrive 'unknown-capability.json'
        [System.IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Records -Depth 10))

        @(Invoke-InvalidCommandRule -Source 'Get-NitpickFixtureStatus -Bogus' -StubPath $Path) |
            Should -HaveCount 0
    }

    It 'honors traversal and suppression for unknown-parameter findings' {
        $Source = 'function Invoke-Example { Get-NitpickFixtureStatus -Bogus }'
        @(Invoke-InvalidCommandRule -Source $Source -StubPath $script:FunctionStub) | Should -HaveCount 0
        @(Invoke-InvalidCommandRule -Source $Source -StubPath $script:FunctionStub -Recurse $true) |
            Should -HaveCount 1

        $Config = @{ Rules = @{ 'Nitpick/InvalidCommandInvocation' = @{ StubPath = $script:FunctionStub } } }
        $Findings = @(Start-Nitpicking -Script 'Get-NitpickFixtureStatus -Bogus' -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation -Output Object -NoSummary)
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/InvalidCommandInvocation'
        $Source = 'Get-NitpickFixtureStatus -Bogus # nitpick disable-line Nitpick/InvalidCommandInvocation'
        @(Start-Nitpicking -Script $Source -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation -Output Object -NoSummary) | Should -HaveCount 0
    }

    It 'still recognizes a qualified command when a local function shadows its name' {
        $Source = 'function Test-Example {}; Example\Test-Example'
        @(Invoke-InvalidCommandRule -Source $Source) | Should -HaveCount 1
    }

    It 'reports multiple invocations once each' {
        $Findings = @(Invoke-InvalidCommandRule -Source 'Test-Example; te')
        $Findings | Should -HaveCount 2
        $Findings[0].ViolationExtent.Text | Should -BeExactly 'Test-Example'
        $Findings[1].ViolationExtent.Text | Should -BeExactly 'te'
    }

    It 'honors nested scriptblock traversal' {
        $Source = 'function Invoke-Example { Test-Example }'
        @(Invoke-InvalidCommandRule -Source $Source) | Should -HaveCount 0
        @(Invoke-InvalidCommandRule -Source $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'checks a real generated stub through Start-Nitpicking' {
        $Config = @{ Rules = @{ 'Nitpick/InvalidCommandInvocation' = @{ StubPath = $script:CoreStub } } }
        $Findings = @(Start-Nitpicking `
            -Script 'Test-ModuleManifest' `
            -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation `
            -Output Object `
            -NoSummary
        )

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/InvalidCommandInvocation'

        @(Start-Nitpicking `
            -Script "Test-ModuleManifest -Path 'a.psd1'" `
            -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation `
            -Output Object `
            -NoSummary
        ) | Should -HaveCount 0
    }

    It 'uses a configured cache through the coordinator without overriding StubPath' {
        $Cache = Join-Path $TestDrive 'rule-cache'
        $File = Update-NitpickModuleStub -Name Microsoft.PowerShell.Core -CacheDirectory $Cache
        $Records = @(Get-Content -LiteralPath $File.FullName -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $Version = [string] $Records[0].ModuleVersion
        $Settings = @{
            ModuleName = 'Microsoft.PowerShell.Core'
            ModuleVersion = $Version
            CacheDirectory = $Cache
        }
        $Config = @{ Rules = @{ 'Nitpick/InvalidCommandInvocation' = $Settings } }
        @(Start-Nitpicking -Script 'Test-ModuleManifest' -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation -Output Object -NoSummary -ErrorAction Stop) |
            Should -HaveCount 1
        $Settings.ModuleName = 'MissingModule'
        $Settings.StubPath = $script:FixtureStub
        @(Start-Nitpicking -Script 'Test-Example' -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation -Output Object -NoSummary -ErrorAction Stop) |
            Should -HaveCount 1
        $Settings.StubPath = ''
        {
            Start-Nitpicking -Script 'Test-Example' -ConfigData $Config `
                -IncludeRule Nitpick/InvalidCommandInvocation -Output Object -NoSummary -ErrorAction Stop
        } | Should -Throw '*No cached stub*'
    }

    It 'is inapplicable without a configured stub' {
        @(Start-Nitpicking `
            -Script 'Test-ModuleManifest' `
            -IncludeRule Nitpick/InvalidCommandInvocation `
            -Output Object `
            -NoSummary
        ) | Should -HaveCount 0

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput('Test-ModuleManifest', [ref] $Tokens, [ref] $ParseErrors)
        { Test-InvalidCommandInvocation -ScriptBlockAst $Ast } |
            Should -Throw '*StubPath*'
    }

    It 'supports native suppression' {
        $Config = @{ Rules = @{ 'Nitpick/InvalidCommandInvocation' = @{ StubPath = $script:FixtureStub } } }
        $Source = 'Test-Example # nitpick disable-line Nitpick/InvalidCommandInvocation'
        @(Start-Nitpicking `
            -Script $Source `
            -ConfigData $Config `
            -IncludeRule Nitpick/InvalidCommandInvocation `
            -Output Object `
            -NoSummary
        ) | Should -HaveCount 0
    }

    It 'provides metadata and is discoverable' {
        $Details = Test-InvalidCommandInvocation -Details
        $Details.Name | Should -Be 'InvalidCommandInvocation'
        $Details.Category | Should -Be 'Correctness'
        $Details.Severity | Should -Be 'Warning'
        @(Find-Nitpick -IncludeRule Nitpick/InvalidCommandInvocation) | Should -HaveCount 1
    }

    It 'rejects invalid or missing stubs explicitly' {
        $BadStub = Join-Path $TestDrive 'bad.json'
        [System.IO.File]::WriteAllText($BadStub, '[{"Name":"Incomplete"}]')
        { Invoke-InvalidCommandRule -Source 'Test-Example' -StubPath $BadStub } |
            Should -Throw -ErrorId 'NitpickInvalidCommandStub*'
        { Invoke-InvalidCommandRule -Source 'Test-Example' -StubPath (Join-Path $TestDrive 'missing.json') } |
            Should -Throw -ErrorId 'NitpickInvalidCommandStub*'
    }

    It 'rejects malformed parameter-set metadata instead of assuming it is optional' {
        $Json = [System.IO.File]::ReadAllText($script:FixtureStub)
        $Records = @(ConvertFrom-Json -InputObject $Json | ForEach-Object { $_ })
        $Records[0].Parameters[0].ParameterSets[0].IsMandatory = 'true'
        $BadStub = Join-Path $TestDrive 'bad-binding.json'
        [System.IO.File]::WriteAllText($BadStub, (ConvertTo-Json -InputObject $Records -Depth 10))
        { Invoke-InvalidCommandRule -Source 'Test-Example' -StubPath $BadStub } |
            Should -Throw -ErrorId 'NitpickInvalidCommandStub*'
    }

    It 'surfaces an invalid configured stub through the coordinator' {
        $Config = @{
            Rules = @{
                'Nitpick/InvalidCommandInvocation' = @{ StubPath = (Join-Path $TestDrive 'missing.json') }
            }
        }
        {
            Start-Nitpicking -Script 'Test-Example' -ConfigData $Config `
                -IncludeRule Nitpick/InvalidCommandInvocation -Output Object -NoSummary -ErrorAction Stop
        } | Should -Throw '*Invalid command metadata stub*'
    }

    It 'does not resolve an ambiguous alias shared by commands' {
        $Json = [System.IO.File]::ReadAllText($script:FixtureStub)
        $Records = @(ConvertFrom-Json -InputObject $Json | ForEach-Object { $_ })
        $Copy = $Records[0].PSObject.Copy()
        $Copy.Name = 'Test-Other'
        $AmbiguousPath = Join-Path $TestDrive 'ambiguous.json'
        $Json = ConvertTo-Json -InputObject @($Records[0], $Copy) -Depth 10
        [System.IO.File]::WriteAllText($AmbiguousPath, $Json)
        @(Invoke-InvalidCommandRule -Source 'te' -StubPath $AmbiguousPath) | Should -HaveCount 0
    }

    It 'does not resolve a cmdlet and function with the same module-qualified name' {
        $Json = [System.IO.File]::ReadAllText($script:FixtureStub)
        $Records = @(ConvertFrom-Json -InputObject $Json | ForEach-Object { $_ })
        $Copy = $Records[0].PSObject.Copy()
        $Copy.CommandType = 'Function'
        $AmbiguousPath = Join-Path $TestDrive 'ambiguous-types.json'
        $Json = ConvertTo-Json -InputObject @($Records[0], $Copy) -Depth 10
        [System.IO.File]::WriteAllText($AmbiguousPath, $Json)
        @(Invoke-InvalidCommandRule -Source 'Example\Test-Example' -StubPath $AmbiguousPath) |
            Should -HaveCount 0
    }
}
