<#
.SYNOPSIS
    Tests if a given rule matches any of the specified patterns.

.DESCRIPTION
    This function iterates over the provided patterns and checks if
    the rule's ID or Name matches any of them.

    If a match is found, it returns $true; otherwise, it returns $false.

.EXAMPLE
    Test if a rule matches any of the specified patterns.

    Test-NitpickRulePattern -Rule $Rule -Patterns @('ID/*', 'Name*')
#>
function Test-NitpickRulePattern {
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [object] $Rule,

        [Parameter(Mandatory)]
        [AllowNull()]
        [string[]] $Patterns
    )

    foreach ($Pattern in $Patterns) {
        $Value = if ($Pattern.Contains('/')) { $Rule.Id } else { $Rule.Name }
        if ($Value -like $Pattern) { return $true }
    }

    return $false
}
