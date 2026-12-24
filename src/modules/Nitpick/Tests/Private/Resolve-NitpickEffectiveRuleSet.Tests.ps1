BeforeAll {
    Import-Module -Name "$PSScriptRoot/../../Nitpick.psd1" -Force
}

AfterAll {
    Remove-Module -Name Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'Resolve-NitpickEffectiveRuleSet' {
    BeforeEach {
        InModuleScope Nitpick {
            (Get-NitpickRegistry).Nitpicks.Clear()
        }
    }

    It 'returns only the built-in package by default' {
        $Rules = InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet }

        @($Rules | Where-Object Namespace -ne Nitpick) | Should -HaveCount 0
        $Rules.Id | Should -Contain 'Nitpick/TypeTestWithUnaryNot'
    }

    It 'merges discovered and registered rules by Id' {
        Register-Nitpick -Name AvoidFoo -Source Personal -Callable { param ($ScriptBlockAst) }

        $Rules = InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet }

        $Rules.Id | Should -Contain 'Local/AvoidFoo'
        $Rules.Id | Should -Contain 'Nitpick/TypeTestWithUnaryNot'
    }

    It 'excludes disabled rules by default and lets explicit selectors include them' {
        Register-Nitpick `
            -Name OptInRule `
            -Source Tests `
            -Enabled $false `
            -Category Style `
            -Callable { param($ScriptBlockAst) }

        $DefaultRules = InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet }

        $CategoryRules = InModuleScope Nitpick {
            Resolve-NitpickEffectiveRuleSet -Category Style
        }

        $ExplicitRules = InModuleScope Nitpick {
            Resolve-NitpickEffectiveRuleSet -IncludeRule Local/OptInRule
        }

        $DefaultRules.Id | Should -Not -Contain 'Local/OptInRule'
        $CategoryRules.Id | Should -Not -Contain 'Local/OptInRule'
        $ExplicitRules.Id | Should -Contain 'Local/OptInRule'
    }

    It 'prefers registered metadata for a same-Id, same-callable discovered candidate' {
        $Predicate = { throw 'selection must not evaluate applicability' }
        $Registered = Register-Nitpick `
            -Namespace Nitpick `
            -Name TypeTestWithUnaryNot `
            -Source Personal `
            -Callable (Get-Command Test-TypeTestWithUnaryNot -Module Nitpick) -Category Quality `
            -Applicability $Predicate `
            -MinimumAnalysisHostVersion ([version] '999.0') `
            -Settings @{ Threshold = @{ Type = 'Integer'; Default = 11; Minimum = 1 } } `
            -PassThru

        $Rules = InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet }

        $Rule = $Rules | Where-Object Id -eq 'Nitpick/TypeTestWithUnaryNot'
        [object]::ReferenceEquals($Rule, $Registered) | Should -BeTrue
        $Rule.Category | Should -Be Quality
        [object]::ReferenceEquals($Rule.Applicability, $Predicate) | Should -BeTrue
        $Rule.MinimumAnalysisHostVersion | Should -Be ([version] '999.0')
        $Rule.Settings.Threshold.Default | Should -Be 11
    }

    It 'filters on registered category metadata after merging descriptors' {
        Register-Nitpick -Namespace Nitpick -Name TypeTestWithUnaryNot -Source Personal `
            -Callable (Get-Command Test-TypeTestWithUnaryNot -Module Nitpick) -Category Formatting

        $Rules = InModuleScope Nitpick {
            Resolve-NitpickEffectiveRuleSet -Category 'Format*' -IncludeRule 'Nitpick/TypeTestWithUnaryNot'
        }

        $Rules | Should -HaveCount 1
        $Rules[0].Category | Should -Be 'Formatting'
    }

    It 'rejects a category that leaves no selected rules' {
        {
            InModuleScope Nitpick {
                Resolve-NitpickEffectiveRuleSet -Category 'Missing*'
            }
        } | Should -Throw '*No eligible Nitpick rules remain*category*'
    }

    It 'throws before returning when a same-Id candidate has a different callable' {
        Register-Nitpick -Namespace Nitpick -Name TypeTestWithUnaryNot -Source Personal `
            -Callable { param ($ScriptBlockAst) }

        { InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet } } | Should -Throw '*Nitpick/TypeTestWithUnaryNot*'
    }

    It 'throws a guidance error for an unmatched literal IncludeRule selector' {
        {
            InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet -IncludeRule 'Nitpick/MissingRule' }
        } | Should -Throw '*No Nitpick rules match the IncludeRule selector(s): Nitpick/MissingRule*'
    }

    It 'allows an unmatched wildcard IncludeRule selector when other rules remain' {
        Mock Find-Nitpick -ModuleName Nitpick {}
        Register-Nitpick -Name SelectionMatch -Source Tests -Callable { param ($ScriptBlockAst) }

        $Rules = InModuleScope Nitpick {
            Resolve-NitpickEffectiveRuleSet -IncludeRule 'Local/SelectionMatch', 'Local/Missing*'
        }

        $Rules.Id | Should -Be 'Local/SelectionMatch'
    }

    It 'keeps only EditorEnabled rules when EditorMode is specified' {
        Register-Nitpick -Name EditorRule -Source Tests -EditorEnabled $true `
            -Callable { param ($ScriptBlockAst) }
        Register-Nitpick -Name NonEditorRule -Source Tests -EditorEnabled $false `
            -Callable { param ($ScriptBlockAst) }

        $Rules = InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet -EditorMode }

        $Rules.Id | Should -Contain 'Local/EditorRule'
        $Rules.Id | Should -Not -Contain 'Local/NonEditorRule'
    }

    It 'throws when excluding every known rule leaves nothing eligible' {
        {
            InModuleScope Nitpick { Resolve-NitpickEffectiveRuleSet -ExcludeRule 'Nitpick/*' }
        } | Should -Throw '*No eligible Nitpick rules remain*'
    }

    It 'validates settings for known excluded registered rules without selecting them' {
        Register-Nitpick `
            -Name SettingsRule `
            -Source Tests `
            -Callable { param($ScriptBlockAst) } `
            -Settings @{ Threshold = @{ Type = 'Integer'; Default = 5; Minimum = 1 } }

        $Rules = InModuleScope Nitpick {
            Resolve-NitpickEffectiveRuleSet `
                -ExcludeRule 'Local/SettingsRule' `
                -RuleSettings @{ 'Local/SettingsRule' = @{ Threshold = 7 } }
        }

        $Rules.Id | Should -Not -Contain 'Local/SettingsRule'
        $Rules.Id | Should -Contain 'Nitpick/TypeTestWithUnaryNot'
    }

    It 'rejects unknown rule IDs and unknown setting names before target selection' {
        {
            InModuleScope Nitpick {
                Resolve-NitpickEffectiveRuleSet -RuleSettings @{
                    'Local/Missing' = @{}
                }
            }
        } | Should -Throw "*unknown Nitpick rule ID 'Local/Missing'*"

        Register-Nitpick `
            -Name SettingsRule `
            -Source Tests `
            -Callable { param($ScriptBlockAst) } `
            -Settings @{ Threshold = @{ Type = 'Integer'; Default = 5; Minimum = 1 } }

        {
            InModuleScope Nitpick {
                Resolve-NitpickEffectiveRuleSet `
                    -ExcludeRule 'Local/SettingsRule' `
                    -RuleSettings @{ 'Local/SettingsRule' = @{ Threshhold = 7 } }
            }
        } | Should -Throw '*Unknown setting*'
    }

    It 'uses registered metadata to validate settings without promoting excluded conflicts' {
        Register-Nitpick `
            -Namespace Nitpick `
            -Name TypeTestWithUnaryNot `
            -Source Tests `
            -Callable { param($ScriptBlockAst) } `
            -Settings @{ Threshold = @{ Type = 'Integer'; Default = 5; Minimum = 1 } }

        $Rules = InModuleScope Nitpick {
            Resolve-NitpickEffectiveRuleSet `
                -ExcludeRule 'Nitpick/TypeTestWithUnaryNot' `
                -RuleSettings @{ 'Nitpick/TypeTestWithUnaryNot' = @{ Threshold = 7 } }
        }

        $Rules.Id | Should -Not -Contain 'Nitpick/TypeTestWithUnaryNot'
    }
}
