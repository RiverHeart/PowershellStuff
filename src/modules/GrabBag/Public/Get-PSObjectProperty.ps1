<#
.SYNOPSIS
    Helper utility to quickly get property values not exposed by Get-Member.

.DESCRIPTION
    Get-PSObjectProperty is a helper utility to quickly retrieve property values
    from objects, especially those not exposed by Get-Member.

    It expands upon a pattern I often write:

        $Object.PSObject.Properties | ft name,value

.EXAMPLE
    Basic usage

    $MyInvocation | Get-PSObjectProperty
#>
function Get-PSObjectProperty {
    [CmdletBinding()]
    [Alias('inspect')]
    param(
        [Parameter(Mandatory,ValueFromPipeline)]
        [object[]] $InputObject,

        [string[]] $Property
    )

    process {
        foreach($Item in $InputObject) {
            $Result = @{}
            $Item.PSObject.Properties |
                Where-Object {
                    -not $Property -or $_.Name -in $Property
                } |
                ForEach-Object {
                    $Result[$_.Name] = $_.Value
                }

            Write-Output $Result
        }
    }
}
