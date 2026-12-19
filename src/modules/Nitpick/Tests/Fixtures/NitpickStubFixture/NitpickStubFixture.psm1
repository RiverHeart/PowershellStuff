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
    [CmdletBinding()]
    param()

    return 'Ready'
}

<#
.SYNOPSIS
    Returns a dynamically supplied detail for the stub fixture.

.EXAMPLE
    Get-NitpickFixtureDynamic -Detail Example

    Returns "Example".
#>
function Get-NitpickFixtureDynamic {
    [CmdletBinding()]
    param()

    dynamicparam {
        $Attributes = [System.Collections.ObjectModel.Collection[System.Attribute]]::new()
        $Attributes.Add([System.Management.Automation.ParameterAttribute]::new())
        $Parameter = [System.Management.Automation.RuntimeDefinedParameter]::new(
            'Detail', [string], $Attributes
        )
        $Parameters = [System.Management.Automation.RuntimeDefinedParameterDictionary]::new()
        $Parameters.Add('Detail', $Parameter)
        return $Parameters
    }

    end {
        return $PSBoundParameters['Detail']
    }
}

Export-ModuleMember -Function Get-NitpickFixtureGreeting, Get-NitpickFixtureStatus, Get-NitpickFixtureDynamic
