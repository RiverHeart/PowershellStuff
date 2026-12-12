<#
.SYNOPSIS
    Returns registered Nitpick hooks.

.DESCRIPTION
    Lists custom Nitpick hooks in the
    Nitpick registry.

.PARAMETER Name
    Exact local name or qualified rule ID (Namespace/Name), case-insensitive.
    A local name can match rules in multiple namespaces.

.PARAMETER Module
    Wildcard patterns for rule namespaces to include.

.PARAMETER Category
    Wildcard patterns for categories to include.

.PARAMETER ExcludeCategory
    Wildcard patterns for categories to exclude.

.PARAMETER ExcludeRule
    Wildcard patterns for qualified rule IDs to exclude.

.PARAMETER ExcludeModule
    Wildcard patterns for rule namespaces to exclude.

.EXAMPLE
    Get a registered Nitpick rule by its local or qualified name.

    Get-Nitpick -Name Local/AvoidFoo

.EXAMPLE
    Get registered Nitpick rules matching a wildcard pattern in
    the local or qualified name.

    Get-Nitpick -Name 'Local/*'
#>
function Get-Nitpick {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Alias('IncludeRule')]
        [string[]] $Name,
        [string[]] $Module,

        [ArgumentCompleter({ Complete-NitpickCategory })]
        [string[]] $Category,

        [string[]] $ExcludeRule,
        [string[]] $ExcludeModule,

        [ArgumentCompleter({ Complete-NitpickCategory })]
        [string[]] $ExcludeCategory
    )

    $Registry = Get-NitpickRegistry

    $Registry.Nitpicks.Values |
        Where-Object {
            $Rule = $_

            $NameIsValid =
                (-not $Name -or (Test-NitpickRulePattern $Rule $Name)) -and
                -not (Test-NitpickRulePattern $Rule $ExcludeRule)

            $CategoryIsValid = -not $Category
            foreach ($Inclusion in $Category) {
                if ($Rule.Category -like $Inclusion) { $CategoryIsValid = $true }
            }
            foreach ($Exclusion in $ExcludeCategory) {
                if ($Rule.Category -like $Exclusion) { $CategoryIsValid = $false }
            }

            $ModuleIsValid = -not $Module
            foreach ($Inclusion in $Module) {
                if ($Rule.Namespace -like $Inclusion) { $ModuleIsValid = $true }
            }
            foreach ($Exclusion in $ExcludeModule) {
                if ($Rule.Namespace -like $Exclusion) { $ModuleIsValid = $false }
            }

            $IsValid = $NameIsValid -and $CategoryIsValid -and $ModuleIsValid

            return $IsValid
        }
}
