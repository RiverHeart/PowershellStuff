<#
.SYNOPSIS
    Returns a greeting for the stub fixture.

.PARAMETER Name
    The name to include in the greeting.

.EXAMPLE
    Get-NitpickFixtureGreeting -Name World

    Returns "Hello, World".
#>
function Get-NitpickFixtureGreeting {
    param(
        [Alias('Who')]
        [ValidateSet('World', 'Friend')]
        [string] $Name
    )

    return "Hello, $Name"
}

<#
.SYNOPSIS
    Returns a fixed status for the stub fixture.

.EXAMPLE
    Get-NitpickFixtureStatus

    Returns "Ready".
#>
function Get-NitpickFixtureStatus {
    return 'Ready'
}

Export-ModuleMember -Function Get-NitpickFixtureGreeting, Get-NitpickFixtureStatus
