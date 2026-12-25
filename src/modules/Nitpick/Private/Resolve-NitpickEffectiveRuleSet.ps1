using namespace System.Collections
using namespace System.Collections.Generic
using namespace System.Management.Automation

<#
.SYNOPSIS
    Resolves the effective set of Nitpick rules for one Start-Nitpicking invocation.

.DESCRIPTION
    Combines package discovery (via Find-Nitpick) with explicitly registered rules
    (via Get-Nitpick) into one Id-keyed effective rule set. Configured settings are
    validated against known descriptors before selection. Literal IncludeRule
    selectors must match a known rule Id before exclusions and editor-mode filtering.
    A configured Enabled property overrides descriptor metadata for default
    selection. Explicit IncludeRule selectors may select disabled rules.
    A registered rule's metadata wins over a same-Id discovered candidate, provided
    both share the same underlying callable; a same-Id, different-callable candidate
    terminates resolution before any target is read. At least one eligible rule must
    remain after exclusions and editor-mode filtering.

.PARAMETER Module
    Module names or literal paths to acquire as rule packages, in addition to the
    built-in package.

.PARAMETER IncludeRule
    Selects qualified rule IDs, including rules with Enabled metadata set to false.
    Supports wildcards. Every literal selector must match a discovered or registered
    rule before exclusions and editor-mode filtering.

.PARAMETER ExcludeRule
    Excludes matching rule IDs. Supports wildcards.

.PARAMETER Category
    Selects categories using wildcard patterns after rule identity resolution.

.PARAMETER ExcludeCategory
    Excludes categories using wildcard patterns after rule identity resolution.

.PARAMETER EditorMode
    Keeps only rules whose EditorEnabled metadata is true.

.PARAMETER RuleSettings
    Project settings and optional Enabled properties keyed by qualified rule ID.
    Configured settings are validated against known descriptors before selection,
    including descriptors later excluded.

.PARAMETER RuleSettingsSource
    Describes where RuleSettings came from in error messages, such as
    "configuration '.\nitpick.psd1'".

.EXAMPLE
    Resolve-NitpickEffectiveRuleSet -IncludeRule 'Nitpick/TypeTestWithUnaryNot'
#>
function Resolve-NitpickEffectiveRuleSet {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string[]] $Module,
        [string[]] $IncludeRule,
        [string[]] $ExcludeRule,
        [string[]] $Category,
        [string[]] $ExcludeCategory,
        [switch] $EditorMode,

        [AllowNull()]
        [IDictionary] $RuleSettings,

        [string] $RuleSettingsSource = 'RuleSettings'
    )

    $DiscoveredRules = [List[object]]::new()

    $FindParam = @{ IncludeDefaults = $true }

    if ($Module) {
        $FindParam.Module = $Module
    }

    Find-Nitpick @FindParam -ErrorAction Stop |
        ForEach-Object { $DiscoveredRules.Add($_) }

    $RegisteredRules = Get-Nitpick

    $KnownRuleIds = [List[string]]::new()
    $DiscoveredRules | ForEach-Object { $KnownRuleIds.Add($_.Id) }
    $RegisteredRules | ForEach-Object { $KnownRuleIds.Add($_.Id) }

    $EnabledById = @{}

    foreach ($Rule in $DiscoveredRules) {
        $EnabledById[$Rule.Id] = $Rule.Enabled
    }

    foreach ($Rule in $RegisteredRules) {
        $EnabledById[$Rule.Id] = $Rule.Enabled
    }

    $HasKnownRuleMatch = @(
        @($RegisteredRules) + @($DiscoveredRules) |
            Where-NitpickIncluded -PropertyPath Id -Include $IncludeRule -Wildcard
    ).Count -gt 0

    if ($null -ne $RuleSettings) {
        $SettingsOnly = ConvertTo-NitpickRuleSettingsMap `
            -RuleSettings $RuleSettings `
            -Source $RuleSettingsSource `
            -ErrorAction Stop

        foreach ($RuleId in $SettingsOnly.Keys) {
            if ($SettingsOnly[$RuleId].Contains('Enabled')) {
                if ($SettingsOnly[$RuleId].Enabled -isnot [bool]) {
                    throw "Enabled for Nitpick rule '$RuleId' in $RuleSettingsSource must be a boolean."
                }

                $EnabledById[$RuleId] = $SettingsOnly[$RuleId].Enabled
                $SettingsOnly[$RuleId].Remove('Enabled')
            }
        }

        # A registered descriptor is the schema authority; discovered descriptors
        # only supply schemas for IDs that are not registered.
        $RegisteredIds = @($RegisteredRules | ForEach-Object { $_.Id })

        $SettingsDescriptors = @($RegisteredRules) + @(
            $DiscoveredRules | Where-Object { $_.Id -notin $RegisteredIds }
        )

        foreach ($Descriptor in $SettingsDescriptors) {
            if ($RuleSettings.Contains($Descriptor.Id) -and $Descriptor.Settings.ContainsKey('Enabled')) {
                throw (
                    "Invalid configuration for Nitpick rule '$($Descriptor.Id)' in $($RuleSettingsSource): " +
                    "'Enabled' is reserved for rule enablement; rename the rule's setting."
                )
            }
        }

        $null = ConvertTo-NitpickRuleSettingsMap `
            -RuleSettings $SettingsOnly `
            -Rule $SettingsDescriptors `
            -Source $RuleSettingsSource `
            -ErrorAction Stop
    }

    $UnmatchedSelectors = foreach ($Selector in $IncludeRule) {
        if (-not [WildcardPattern]::ContainsWildcardCharacters($Selector) -and
            -not ($KnownRuleIds | Where-Object { $_ -like $Selector })
        ) {
            $Selector
        }
    }

    if ($UnmatchedSelectors.Count -gt 0) {
        throw ((
            "No Nitpick rules match the IncludeRule selector(s): {0}. " +
            "Use qualified rule IDs (for example, Nitpick/TypeTestWithUnaryNot, not TypeTestWithUnaryNot " +
            "or Test-TypeTestWithUnaryNot). Use Find-Nitpick for discovery and Get-Nitpick for registered rules."
        ) -f ($UnmatchedSelectors -join ', '))
    }

    $EffectiveRules = @{}

    $RegisteredRules |
        Where-NitpickIncluded `
            -PropertyPath Id `
            -Include $IncludeRule `
            -Exclude $ExcludeRule `
            -Wildcard |
        Where-Object { $IncludeRule -or $EnabledById[$_.Id] } |
            ForEach-Object { $EffectiveRules[$_.Id] = $_ }

    $DiscoveredRules |
        Where-NitpickIncluded `
            -PropertyPath Id `
            -Include $IncludeRule `
            -Exclude $ExcludeRule `
            -Wildcard |
        Where-Object { $IncludeRule -or $EnabledById[$_.Id] } |
            ForEach-Object {
                $Existing = $EffectiveRules[$_.Id]
                if ($Existing) {
                    if (-not (Test-NitpickCallableIdentity -Left $Existing.Callable -Right $_.Callable)) {
                        throw "Different Nitpick callables share the rule ID '$($_.Id)'. Exclude the rule or remove the conflicting registration/module."
                    }

                    return
                }
                $EffectiveRules[$_.Id] = $_
            }

    [object[]] $Rules = @(
        $EffectiveRules.Values |
            Where-NitpickIncluded `
                -PropertyPath Category `
                -Include $Category `
                -Exclude $ExcludeCategory `
                -Wildcard |
            Where-Object { -not $EditorMode -or $_.EditorEnabled }
    )

    if (-not $Rules) {
        if ($KnownRuleIds.Count -eq 0) {
            throw 'No Nitpick rules were discovered or registered. Import a rule module or register a rule before running Start-Nitpicking.'
        }

        if (-not $HasKnownRuleMatch) {
            throw ((
                'No Nitpick rules match the IncludeRule selector(s): {0}. ' +
                'Use Find-Nitpick for discovery and Get-Nitpick for registered rules.'
            ) -f ($IncludeRule -join ', '))
        }

        if ($Category -or $ExcludeCategory) {
            throw 'No eligible Nitpick rules remain after exclusions, enablement, category, and editor-mode filtering.'
        }

        throw 'No eligible Nitpick rules remain after exclusions, enablement, and editor-mode filtering.'
    }

    return $Rules
}
