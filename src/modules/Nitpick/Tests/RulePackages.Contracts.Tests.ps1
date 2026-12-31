BeforeAll {
    Import-Module -Name (Join-Path $PSScriptRoot '..\Nitpick.psd1') -Force -ErrorAction Stop

    function New-ContractRulePackage {
        param (
            [Parameter(Mandatory)]
            [string] $Name,

            [Parameter(Mandatory)]
            [string] $Root
        )

        $Directory = New-Item -Path (Join-Path $Root $Name) -ItemType Directory
        $ParentPath = Join-Path $Directory.FullName ($Name + '.psm1')
        $RulesPath = Join-Path $Directory.FullName ($Name + 'Rules.psm1')
        $RulesManifestPath = Join-Path $Directory.FullName ($Name + 'Rules.psd1')
        $ManifestPath = Join-Path $Directory.FullName ($Name + '.psd1')

        Set-Content -LiteralPath $ParentPath -Value @'
function Test-ParentRule { param ($ScriptBlockAst) }
Export-ModuleMember -Function Test-ParentRule
'@

        Set-Content -LiteralPath $RulesPath -Value @'
function Get-ContractMessage { 'Declared rule executed.' }
function Test-ContractRule {
    param ($ScriptBlockAst)
    New-NitpickFinding -RuleId 'Local/ContractRule' -Message (Get-ContractMessage) `
        -Severity Information -ViolationExtent $ScriptBlockAst.Extent `
        -ScriptPath '<ScriptBlock>' `
        -Explanation 'Rule package contract.'
}
function Test-HiddenContractRule { param ($ScriptBlockAst) }
function Test-InvalidContractRule { param ($FilePath) }
Export-ModuleMember -Function Test-ContractRule, Test-InvalidContractRule
'@
        New-ModuleManifest -Path $RulesManifestPath -RootModule ($Name + 'Rules.psm1') `
            -ModuleVersion '1.0.0' -FunctionsToExport Test-ContractRule, Test-InvalidContractRule `
            -PrivateData @{ Linting = @{} }
        Set-ContractManifestLinting -ManifestPath $RulesManifestPath -Linting @{
            OwnerModule = $Name + '.psd1'
            Rules = @('Test-ContractRule')
        }

        New-ModuleManifest -Path $ManifestPath -RootModule ($Name + '.psm1') `
            -ModuleVersion '1.0.0' -FunctionsToExport Test-ParentRule `
            -PrivateData @{ Linting = @{} }

        Set-ContractManifestLinting -ManifestPath $ManifestPath -Linting @{
            Rules = @('Test-ParentRule')
            RuleModules = @($Name + 'Rules.psd1')
        }

        [pscustomobject] @{
            Name = $Name
            Directory = $Directory.FullName
            ManifestPath = $ManifestPath
            ParentPath = $ParentPath
            RulesPath = $RulesPath
            RulesManifestPath = $RulesManifestPath
        }
    }

    function Set-ContractManifestLinting {
        # New-ModuleManifest stringifies nested hashtable values passed through
        # -PrivateData (for example 'System.Collections.Hashtable') instead of
        # serializing them as a literal. Patch the resulting placeholder line
        # with real nested hashtable syntax so Import-PowerShellDataFile can
        # read it back as a hashtable.
        param (
            [Parameter(Mandatory)]
            [string] $ManifestPath,

            [Parameter(Mandatory)]
            [AllowEmptyCollection()]
            [hashtable] $Linting
        )

        $EntryLines = foreach ($Key in $Linting.Keys) {
            if ($Linting[$Key] -is [string]) {
                "        $Key = '$($Linting[$Key])'"
            } else {
                $QuotedValues = @($Linting[$Key]) | ForEach-Object { "'$_'" }
                "        $Key = @($($QuotedValues -join ', '))"
            }
        }

        $LintingLiteral = if ($EntryLines.Count -gt 0) {
            "@{`n$($EntryLines -join "`n")`n    }"
        } else {
            '@{}'
        }

        $Content = Get-Content -LiteralPath $ManifestPath -Raw
        $Pattern = '(?ms)^[ \t]*Linting[ \t]*=[ \t]*(?:''System\.Collections\.Hashtable''|@\{.*?^[ \t]*\})'
        $Patched = [regex]::Replace($Content, $Pattern, "    Linting = $LintingLiteral")
        Set-Content -LiteralPath $ManifestPath -Value $Patched -NoNewline
    }
}

AfterAll {
    Remove-Module -Name Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'Nitpick rule package contracts' -Tag 'RulePackageContract' {
    BeforeEach {
        InModuleScope Nitpick { (Get-NitpickRegistry).Nitpicks.Clear() }
        $ContractRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $ContractRoot -ItemType Directory
    }

    AfterEach {
        InModuleScope Nitpick -Parameters @{ Root = $ContractRoot } {
            param ($Root)
            (Get-NitpickRegistry).Nitpicks.Clear()
            $ToRemove = @(Get-Module -All | Where-Object { $_.ModuleBase -like "$Root\*" })
            $ToRemove | Remove-Module -Force
        }
    }

    Context 'Existing invariants retained through migration' {
        It 'does not persist rules discovered by repeated invocations' {
            foreach ($Invocation in 1..2) {
                $Results = @(Start-Nitpicking -Script '-not ($Value -is [int])' `
                    -IncludeRule Nitpick/TypeTestWithUnaryNot -ConfigData @{} -Output Object -ErrorAction Stop)
                $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
                $Summary.RuleCount | Should -Be 1
                $Results.RuleId | Should -Contain 'Nitpick/TypeTestWithUnaryNot'
                @(Get-Nitpick) | Should -HaveCount 0
            }
        }

        It 'preserves explicitly registered metadata for the same discovered callable' {
            $Rule = Register-Nitpick -Callable (Get-Command Test-TypeTestWithUnaryNot -Module Nitpick) `
                -Category Quality -Source Personal -PassThru -ErrorAction Stop

            $Results = @(Start-Nitpicking -Script '-not ($Value -is [int])' `
                -IncludeRule Nitpick/TypeTestWithUnaryNot -ConfigData @{} -Output Object -NoSummary -ErrorAction Stop)
            $Results | Should -HaveCount 1
            $Results[0].RuleId | Should -Be 'Nitpick/TypeTestWithUnaryNot'

            $Remaining = @(Get-Nitpick)
            $Remaining | Should -HaveCount 1

            [object]::ReferenceEquals($Remaining[0], $Rule) | Should -BeTrue

            $Remaining[0].Category | Should -Be Quality
            $Remaining[0].Source | Should -Be Personal
        }

        It 'terminates failed selection before reading targets or writing fixes' {
            Mock New-AstDocument -ModuleName Nitpick { throw 'Targets must not be read.' }
            Mock Save-AstDocument -ModuleName Nitpick { throw 'Targets must not be written.' }
            {
                Start-Nitpicking -Path $ContractRoot -IncludeRule MissingContractRule `
                    -FixMode Apply -Output Object -ErrorAction Continue
            } | Should -Throw '*No Nitpick rules match*'

            Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
            Should -Invoke Save-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It

            @(Get-Nitpick) | Should -HaveCount 0
        }

        It 'retains supporting module scope and private helpers without exporting global commands' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $Module = New-Module -ReturnResult -ArgumentList $Package.RulesPath -ScriptBlock {
                param ($Path)
                Import-Module -Name $Path -Scope Local -PassThru -ErrorAction Stop
                Export-ModuleMember -Function @() -Alias @()
            }

            $Rule = New-Nitpick -Callable $Module.ExportedCommands['Test-ContractRule']

            $Findings = @($Rule.Invoke({}.Ast))
            $Findings | Should -HaveCount 1
            $Findings[0].Message | Should -Be 'Declared rule executed.'

            @(Get-Command Test-ContractRule -ErrorAction SilentlyContinue) | Should -HaveCount 0
            @(Get-Nitpick) | Should -HaveCount 0
        }

        It 'keeps native coordinated correction previews transactional' {
            $Path = Join-Path $ContractRoot 'Source.ps1'
            $Source = '-not ($Value -is [int])'
            Set-Content -LiteralPath $Path -Value $Source -NoNewline
            $Results = @(Start-Nitpicking -Path $Path -IncludeRule Nitpick/TypeTestWithUnaryNot `
                -ConfigData @{} -FixMode Preview -Output Object -ErrorAction Stop)

            $Preview = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
            $Preview.Report.EffectiveText | Should -Be ' ($Value -isnot [int])'
            $Preview.Proposal.AcceptedCorrections | Should -HaveCount 1
            $Preview.Application.AppliedCorrections | Should -HaveCount 0
            $Preview.Proposal.AcceptedCorrections[0].TextEdits | Should -HaveCount 2

            [System.IO.File]::ReadAllText($Path) | Should -Be $Source
        }
    }

    Context 'Phase 1: qualified identity' {
        It 'keeps local Name and descriptive Source separate from the default scriptblock ID' {
            $Rule = New-Nitpick -Name AvoidFoo -Source Personal -Callable { param ($ScriptBlockAst) }
            $Rule.Name | Should -Be AvoidFoo
            $Rule.Namespace | Should -Be Local
            $Rule.Id | Should -Be 'Local/AvoidFoo'
            $Rule.Source | Should -Be Personal
        }

        It 'allows an explicit registration namespace without changing Source' {
            $Rule = New-Nitpick `
                -Namespace ProjectChecks `
                -Name AvoidFoo `
                -Source Personal `
                -Callable { param ($ScriptBlockAst) }

            $Rule.Id | Should -Be 'ProjectChecks/AvoidFoo'
            $Rule.Source | Should -Be Personal
        }

        It 'defaults command identity to its implementing module namespace' {
            $Rule = New-Nitpick -Callable (Get-Command Test-TypeTestWithUnaryNot -Module Nitpick)
            $Rule.Name | Should -Be TypeTestWithUnaryNot
            $Rule.Namespace | Should -Be Nitpick
            $Rule.Id | Should -Be 'Nitpick/TypeTestWithUnaryNot'
        }

        It 'uses the declared namespace when a rule is implemented by a supporting module' {
            $Module = New-Module -Name WPFRules -ScriptBlock {
                function Test-AvoidBlockingUI {
                    param($ScriptBlockAst)
                }
                Export-ModuleMember -Function Test-AvoidBlockingUI
            }

            $Callable = $Module.ExportedCommands['Test-AvoidBlockingUI']

            $Rule = New-Nitpick -Namespace WPF -Callable $Callable
            $Rule.Id | Should -Be 'WPF/AvoidBlockingUI'
            $Rule.Callable.ModuleName | Should -Be WPFRules
        }

        It 'does not accept namespace ownership from callable Details metadata' {
            $Module = New-Module -Name IdentityMetadataRules -ScriptBlock {
                function Test-IdentityMetadata {
                    [CmdletBinding(DefaultParameterSetName='Rule')]
                    param(
                        [Parameter(Mandatory,ParameterSetName='Rule')]
                        $ScriptBlockAst,

                        [Parameter(Mandatory,ParameterSetName='Details')]
                        [switch] $Details
                    )
                    if ($Details) {
                        return [pscustomobject]@{
                            Namespace = 'Spoofed'
                            Name = 'IdentityMetadata'
                            Source = 'Metadata'
                        }
                    }
                }
                Export-ModuleMember -Function Test-IdentityMetadata
            }

            $Rule = New-Nitpick -Callable $Module.ExportedCommands['Test-IdentityMetadata']
            $Rule.Namespace | Should -Be IdentityMetadataRules
            $Rule.Id | Should -Be 'IdentityMetadataRules/IdentityMetadata'
        }

        It 'rejects invalid identity segments: <Namespace>/<Name>' -ForEach @(
            @{ Namespace = ''; Name = 'AvoidFoo' }
            @{ Namespace = ' '; Name = 'AvoidFoo' }
            @{ Namespace = 'Project/Checks'; Name = 'AvoidFoo' }
            @{ Namespace = 'Project\Checks'; Name = 'AvoidFoo' }
            @{ Namespace = 'Project*'; Name = 'AvoidFoo' }
            @{ Namespace = 'Project?'; Name = 'AvoidFoo' }
            @{ Namespace = 'Project[Checks]'; Name = 'AvoidFoo' }
            @{ Namespace = 'Project'; Name = '' }
            @{ Namespace = 'Project'; Name = ' ' }
            @{ Namespace = 'Project'; Name = 'Avoid/Foo' }
            @{ Namespace = 'Project'; Name = 'Avoid\Foo' }
            @{ Namespace = 'Project'; Name = 'Avoid*' }
        ) {
            {
                New-Nitpick -Namespace $Namespace -Name $Name -Source Personal `
                    -Callable { param ($ScriptBlockAst) } -ErrorAction Stop
            } | Should -Throw
        }
    }

    Context 'Phases 2 and 3: explicit sources (pending resolver and discovery)' {
        It 'reuses an explicitly named loaded instance without reloading its callable' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $Module = Import-Module -Name $Package.RulesPath -PassThru -ErrorAction Stop
            $Rules = @(Find-Nitpick -Module NitpickContractPackageRules)
            $Rules | Should -HaveCount 1
            [object]::ReferenceEquals($Rules[0].Callable.Module, $Module) | Should -BeTrue
        }

        It 'rejects an ambiguous loaded module name rather than choosing a version' {
            $FirstRoot = New-Item -Path (Join-Path $ContractRoot 'First') -ItemType Directory
            $SecondRoot = New-Item -Path (Join-Path $ContractRoot 'Second') -ItemType Directory
            $First = New-ContractRulePackage -Name NitpickContractPackage -Root $FirstRoot.FullName
            $Second = New-ContractRulePackage -Name NitpickContractPackage -Root $SecondRoot.FullName

            New-ModuleManifest `
                -Path $Second.ManifestPath `
                -RootModule 'NitpickContractPackage.psm1' `
                -ModuleVersion '2.0.0' `
                -FunctionsToExport Test-ParentRule

            $FirstModule = Import-Module -Name $First.ManifestPath -PassThru -ErrorAction Stop
            $SecondModule = Import-Module -Name $Second.ManifestPath -PassThru -ErrorAction Stop

            [object]::ReferenceEquals($FirstModule, $SecondModule) | Should -BeFalse

            { Find-Nitpick -Module NitpickContractPackage -ErrorAction Stop } |
                Should -Throw '*ambiguous*'
        }

        It 'pins a literal path despite a same-named module already being loaded elsewhere' {
            $FirstRoot = New-Item -Path (Join-Path $ContractRoot 'First') -ItemType Directory
            $SecondRoot = New-Item -Path (Join-Path $ContractRoot 'Second') -ItemType Directory
            $First = New-ContractRulePackage -Name NitpickContractPackage -Root $FirstRoot.FullName
            $Second = New-ContractRulePackage -Name NitpickContractPackage -Root $SecondRoot.FullName

            Import-Module -Name $First.RulesPath -ErrorAction Stop

            $Rules = @(Find-Nitpick -Module $Second.RulesPath)
            $Rules | Should -HaveCount 1
            $Rules[0].Callable.Module.Path | Should -Be $Second.RulesPath
        }

        It 'resolves bare manifest filenames relative to the current location' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            Push-Location -LiteralPath $Package.Directory
            try {
                $Rules = @(Find-Nitpick -Module 'NitpickContractPackage.psd1')
                $Rules.Id | Should -Contain 'NitpickContractPackage/ContractRule'
            } finally {
                Pop-Location
            }
        }

        It 'does not execute module code while resolving an invalid static declaration graph' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $Marker = Join-Path $ContractRoot 'Imported.txt'
            Set-Content -LiteralPath $Package.RulesPath -Value "Set-Content -LiteralPath '$Marker' -Value imported"
            New-ModuleManifest -Path $Package.ManifestPath -RootModule 'NitpickContractPackage.psm1' `
                -ModuleVersion '1.0.0' -PrivateData @{ Linting = @{} }

            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{
                RuleModules = @('NitpickContractPackageRules.psm1', 'Missing.psm1')
            }

            { Find-Nitpick -Module $Package.ManifestPath -ErrorAction Stop } |
                Should -Throw '*Missing.psm1*'

            Test-Path -LiteralPath $Marker | Should -BeFalse
        }
    }

    Context 'Phase 3: manifest package acquisition' {
        It 'returns rule descriptors with the declared owner and implementing callable' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $Rules = @(Find-Nitpick -Module $Package.ManifestPath)
            $Rules | Should -HaveCount 2

            $Rule = $Rules | Where-Object Id -eq 'NitpickContractPackage/ContractRule'
            $Rule.Name | Should -Be ContractRule
            $Rule.Namespace | Should -Be NitpickContractPackage
            $Rule.Callable.Name | Should -Be Test-ContractRule
            $Rule.Callable.Module.Path | Should -Be $Package.RulesPath

            @(Get-Nitpick) | Should -HaveCount 0
        }

        It 'loads supporting rule modules without initializing a rule-modules-only parent' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            Set-Content -LiteralPath $Package.ParentPath -Value 'throw "Parent must not initialize."'
            New-ModuleManifest -Path $Package.ManifestPath -RootModule 'NitpickContractPackage.psm1' `
                -ModuleVersion '1.0.0' -PrivateData @{ Linting = @{} }

            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{
                RuleModules = @('NitpickContractPackageRules.psm1')
            }

            $Rules = @(Find-Nitpick -Module $Package.ManifestPath -ErrorAction Stop)
            $Rules | Should -HaveCount 1
            $Rules[0].Id | Should -Be 'NitpickContractPackage/ContractRule'
            @(Get-Command Test-ContractRule -ErrorAction SilentlyContinue) | Should -HaveCount 0
        }

        It 'treats an empty Linting declaration as empty rather than fallback discovery' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            New-ModuleManifest `
                -Path $Package.ManifestPath `
                -RootModule 'NitpickContractPackage.psm1' `
                -ModuleVersion '1.0.0' `
                -FunctionsToExport Test-ParentRule `
                -PrivateData @{ Linting = @{} }

            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{}
            @(Find-Nitpick -Module $Package.ManifestPath) | Should -HaveCount 0
        }

        It 'preserves the declared owner when acquiring a supporting module directly' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $Rules = @(Find-Nitpick -Module $Package.RulesPath)
            $Rules | Should -HaveCount 1
            $Rules[0].Id | Should -Be 'NitpickContractPackage/ContractRule'
        }

        It 'rejects a supporting module whose owner does not reciprocally declare it' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{
                Rules = @('Test-ParentRule')
            }

            { Find-Nitpick -Module $Package.RulesManifestPath -ErrorAction Stop } |
                Should -Throw '*does not reciprocally declare it*'
        }

        It 'rejects a supporting module with a stale owner path before importing it' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            Set-ContractManifestLinting -ManifestPath $Package.RulesManifestPath -Linting @{
                OwnerModule = 'MissingOwner.psd1'
                Rules = @('Test-ContractRule')
            }

            { Find-Nitpick -Module $Package.RulesManifestPath -ErrorAction Stop } |
                Should -Throw '*unresolvable OwnerModule*'
        }

        It 'rejects an owner link that conflicts with the declaring package' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $null = New-ContractRulePackage -Name OtherPackage -Root $ContractRoot
            Set-ContractManifestLinting -ManifestPath $Package.RulesManifestPath -Linting @{
                OwnerModule = '..\OtherPackage\OtherPackage.psd1'
                Rules = @('Test-ContractRule')
            }

            { Find-Nitpick -Module $Package.ManifestPath -ErrorAction Stop } |
                Should -Throw '*does not declare this supporting module*'
        }

        It 'rejects duplicate local names from supporting modules under one owner' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $SecondRulesPath = Join-Path $Package.Directory 'ExtraRules.psm1'
            $SecondRulesManifestPath = Join-Path $Package.Directory 'ExtraRules.psd1'
            Set-Content -LiteralPath $SecondRulesPath -Value @'
function Test-ContractRule { param ($ScriptBlockAst) }
Export-ModuleMember -Function Test-ContractRule
'@
            New-ModuleManifest -Path $SecondRulesManifestPath -RootModule 'ExtraRules.psm1' `
                -ModuleVersion '1.0.0' -FunctionsToExport Test-ContractRule `
                -PrivateData @{ Linting = @{} }
            Set-ContractManifestLinting -ManifestPath $SecondRulesManifestPath -Linting @{
                OwnerModule = $Package.Name + '.psd1'
                Rules = @('Test-ContractRule')
            }
            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{
                Rules = @('Test-ParentRule')
                RuleModules = @(($Package.Name + 'Rules.psd1'), 'ExtraRules.psd1')
            }

            {
                Start-Nitpicking -Script {} -Module $Package.ManifestPath `
                    -IncludeRule "$($Package.Name)/ContractRule" -Output Object
            } | Should -Throw "*Different Nitpick callables share the rule ID '$($Package.Name)/ContractRule'*"
        }

        It 'acquires the same owner ID through either manifest without importing the parent' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            Set-Content -LiteralPath $Package.ParentPath -Value 'throw "Parent must not initialize."'
            New-ModuleManifest -Path $Package.ManifestPath -RootModule 'NitpickContractPackage.psm1' `
                -ModuleVersion '1.0.0' -PrivateData @{ Linting = @{} }
            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{
                RuleModules = @('NitpickContractPackageRules.psd1')
            }

            $ViaParent = @(Find-Nitpick -Module $Package.ManifestPath -ErrorAction Stop)
            $ViaRulesModule = @(Find-Nitpick -Module $Package.RulesManifestPath -ErrorAction Stop)

            $ViaParent | Should -HaveCount 1
            $ViaRulesModule | Should -HaveCount 1
            $ViaParent[0].Id | Should -Be 'NitpickContractPackage/ContractRule'
            $ViaRulesModule[0].Id | Should -Be 'NitpickContractPackage/ContractRule'
            $ViaParent[0].Callable.Module.Path | Should -Be $Package.RulesPath
            $ViaRulesModule[0].Callable.Module.Path | Should -Be $Package.RulesPath
            Get-Module -All |
                Where-Object { $_.Path -eq $Package.ParentPath -or $_.Path -eq $Package.ManifestPath } |
                Should -BeNullOrEmpty
        }

        It 'rejects an explicitly declared invalid rule rather than ignoring it' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            New-ModuleManifest `
                -Path $Package.ManifestPath `
                -RootModule 'NitpickContractPackageRules.psm1' `
                -ModuleVersion '1.0.0' `
                -FunctionsToExport Test-InvalidContractRule `
                -PrivateData @{ Linting = @{} }

            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{
                Rules = @('Test-InvalidContractRule')
            }

            { Find-Nitpick -Module $Package.ManifestPath -ErrorAction Stop } |
                Should -Throw '*Test-InvalidContractRule*'
        }

        It 'rejects cycles in supporting module declarations' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            New-ModuleManifest -Path $Package.ManifestPath -ModuleVersion '1.0.0' `
                -PrivateData @{ Linting = @{} }

            Set-ContractManifestLinting -ManifestPath $Package.ManifestPath -Linting @{
                RuleModules = @('NitpickContractPackage.psd1')
            }

            { Find-Nitpick -Module $Package.ManifestPath -ErrorAction Stop } | Should -Throw '*cycle*'
        }

        It 'reserves Local against module packages' {
            $Package = New-ContractRulePackage -Name Local -Root $ContractRoot
            { Find-Nitpick -Module $Package.ManifestPath -ErrorAction Stop } | Should -Throw '*Local*reserved*'
        }
    }

    Context 'Phase 4: native API cutover' {
        It 'loads packages additively and limits execution with a namespace selector' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $BuiltInRuleCount = @(Find-Nitpick -ErrorAction Stop | Where-Object Enabled).Count
            $Results = @(Start-Nitpicking -Script {} -Module $Package.ManifestPath `
                -ConfigData @{} -Output Object -ErrorAction Stop)
            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
            $Summary.RuleCount | Should -Be ($BuiltInRuleCount + 2)
            $Limited = @(Start-Nitpicking -Script {} -Module $Package.ManifestPath `
                -IncludeRule 'NitpickContractPackage/*' -ConfigData @{} -Output Object -ErrorAction Stop)

            $LimitedSummary = $Limited | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
            $LimitedSummary.RuleCount | Should -Be 2

            @(Get-Nitpick) | Should -HaveCount 0
        }

        It 'does not discover unrelated loaded modules or undeclared nested rules' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            Import-Module -Name $Package.RulesPath -ErrorAction Stop
            $Rules = @(Find-Nitpick)
            @($Rules | Where-Object Namespace -ne Nitpick) | Should -HaveCount 0

            New-ModuleManifest -Path $Package.ManifestPath -ModuleVersion '1.0.0' `
                -NestedModules 'NitpickContractPackageRules.psm1' -FunctionsToExport @()

            @(Find-Nitpick -Module $Package.ManifestPath) | Should -HaveCount 0
        }

        It 'permits equal local names from different package namespaces' {
            $Alpha = New-ContractRulePackage -Name NitpickContractAlpha -Root $ContractRoot
            $Beta = New-ContractRulePackage -Name NitpickContractBeta -Root $ContractRoot
            $Results = @(
                Start-Nitpicking `
                    -Script {} `
                    -Module $Alpha.ManifestPath,$Beta.ManifestPath `
                    -IncludeRule 'NitpickContractAlpha/ContractRule','NitpickContractBeta/ContractRule' `
                    -Output Object
            )

            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
            $Summary.RuleCount | Should -Be 2
            $Summary.FindingCount | Should -Be 2
        }

        It 'uses case-insensitive qualified registry lookup and exact removal' {
            $Rule = Register-Nitpick -Name AvoidFoo -Source Personal `
                -Callable { param ($ScriptBlockAst) } -PassThru

            [object]::ReferenceEquals((Get-Nitpick -Name 'local/avoidfoo'), $Rule) | Should -BeTrue
            Unregister-Nitpick -Id 'LOCAL/AVOIDFOO'
            @(Get-Nitpick) | Should -HaveCount 0
        }

        It 'preserves registered overrides and deduplicates matching package callables' {
            $Descriptor = Find-Nitpick -IncludeRule 'Nitpick/TypeTestWithUnaryNot'
            $Registered = Register-Nitpick -Callable $Descriptor -Category Quality -Source Personal -PassThru
            $Results = @(Start-Nitpicking -Script {} -IncludeRule 'Nitpick/TypeTestWithUnaryNot' -Output Object)
            $Results[0].RuleCount | Should -Be 1
            [object]::ReferenceEquals((Get-Nitpick -Name $Descriptor.Id), $Registered) | Should -BeTrue
            $Registered.Category | Should -Be Quality
            $Registered.Source | Should -Be Personal
        }

        It 'rejects conflicting selected IDs before reading targets but allows their exclusion' {
            $Registered = Register-Nitpick -Namespace Nitpick -Name TypeTestWithUnaryNot -Source Personal `
                -Callable { param ($ScriptBlockAst) } -PassThru

            Mock New-AstDocument -ModuleName Nitpick { throw 'Targets must not be read.' }
            {
                Start-Nitpicking -Script {} -IncludeRule 'Nitpick/TypeTestWithUnaryNot' -ErrorAction Continue
            } | Should -Throw '*Nitpick/TypeTestWithUnaryNot*'
            Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It

            [object]::ReferenceEquals((Get-Nitpick -Name $Registered.Id), $Registered) | Should -BeTrue

            {
                Start-Nitpicking -Script {} -ExcludeRule 'Nitpick/TypeTestWithUnaryNot' -Output Object
            } | Should -Throw 'Targets must not be read.'
            Should -Invoke New-AstDocument -ModuleName Nitpick -Times 1 -Exactly -Scope It
        }

        It 'rejects unqualified native selectors instead of inferring a namespace' {
            { Start-Nitpicking -Script {} -IncludeRule TypeTestWithUnaryNot -ErrorAction Continue } |
                Should -Throw '*TypeTestWithUnaryNot*'
        }

        It 'validates literal IDs before exclusions while allowing unmatched qualified wildcards' {
            {
                Start-Nitpicking -Script {} -IncludeRule 'Nitpick/TypeTestWithUnaryNot','Local/Missing' `
                    -ExcludeRule 'Local/*' -ErrorAction Continue
            } | Should -Throw '*Local/Missing*'
            $Results = @(Start-Nitpicking -Script {} `
                -IncludeRule 'Nitpick/TypeTestWithUnaryNot','Local/Missing*' -Output Object)
            $Results[0].RuleCount | Should -Be 1
        }

        It 'replaces source parameters without replacing analyzed-file filters' {
            $Parameters = (Get-Command Start-Nitpicking).Parameters.Keys
            $Parameters | Should -Contain Module
            $Parameters | Should -Not -Contain RulePath
            $Parameters | Should -Not -Contain RuleModule
            $Parameters | Should -Contain IncludePath
            $Parameters | Should -Contain ExcludePath
        }
    }

    Context 'Phase 5: coordinator-owned identity' {
        It 'replaces producer identity with the executing qualified rule' {
            $Package = New-ContractRulePackage -Name NitpickContractPackage -Root $ContractRoot
            $ProducerText = Get-Content -LiteralPath $Package.RulesPath -Raw
            $ProducerText = $ProducerText.Replace("-RuleId 'Local/ContractRule'", "-RuleId 'WrongOwner/WrongProducer'")
            Set-Content -LiteralPath $Package.RulesPath -Value $ProducerText
            $Results = @(Start-Nitpicking -Script {} -Module $Package.ManifestPath `
                -IncludeRule 'NitpickContractPackage/ContractRule' -Output Object)

            $Findings = @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' })
            $Findings | Should -HaveCount 1
            $Findings[0].RuleId | Should -Be 'NitpickContractPackage/ContractRule'

        }

        It 'distinguishes equal local names from two declaring packages in text and object output' {
            $First = New-ContractRulePackage -Name FirstPackage -Root $ContractRoot
            $Second = New-ContractRulePackage -Name SecondPackage -Root $ContractRoot
            $Parameters = @{
                Script = {}; Module = @($First.ManifestPath, $Second.ManifestPath)
                IncludeRule = @('FirstPackage/ContractRule', 'SecondPackage/ContractRule')
                NoSummary = $true; ErrorAction = 'Stop'
            }
            $Findings = @(Start-Nitpicking @Parameters -Output Object)
            $Findings | Should -HaveCount 2
            @($Findings.RuleId | Sort-Object) |
                Should -Be @('FirstPackage/ContractRule', 'SecondPackage/ContractRule')
            $Text = Start-Nitpicking @Parameters
            $Text | Should -Match 'FirstPackage/ContractRule'
            $Text | Should -Match 'SecondPackage/ContractRule'
        }

        It 'retains qualified IDs through preview and corrected-source reanalysis' {
            $Results = @(Start-Nitpicking -Script '-not ($Value -is [int])' `
                -IncludeRule 'Nitpick/TypeTestWithUnaryNot' -FixMode Preview -Output Object)

            $Preview = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
            $Preview.Report.EffectiveText | Should -Be ' ($Value -isnot [int])'
            $Preview.Report.EffectiveFindings | Should -HaveCount 0
            $Preview.Proposal.AcceptedCorrections | Should -HaveCount 1
            $Preview.Proposal.WasReanalyzed | Should -BeTrue

            $Ids = @($Preview.Proposal.AcceptedCorrections.RuleId | Sort-Object -Unique)
            $Ids | Should -HaveCount 1
            $Ids[0] | Should -Be 'Nitpick/TypeTestWithUnaryNot'
        }
    }
}
