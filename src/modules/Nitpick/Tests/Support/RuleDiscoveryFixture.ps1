# Dot-source in BeforeAll after importing Nitpick. Reuse descriptors within the
# test file without bypassing rule selection or acquisition of other packages.
$BuiltInRuleFixture = @(Find-Nitpick -ErrorAction Stop)
$RuleDiscovery = @{ UseRealDiscovery = $false; Rules = $BuiltInRuleFixture }

Mock Get-NitpickPackage -ModuleName Nitpick -ParameterFilter {
    $Module -eq 'Nitpick' -and -not $RuleDiscovery.UseRealDiscovery
} {
    Write-Output $RuleDiscovery.Rules
}
