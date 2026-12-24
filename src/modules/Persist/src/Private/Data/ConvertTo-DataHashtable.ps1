<#
.SYNOPSIS
    Converts JSON objects to hashtables without changing array shapes.

.PARAMETER Value
    Value returned by ConvertFrom-Json.

.EXAMPLE
    Convert a JSON object in Persist's module scope.

    & (Get-Module Persist) { ConvertTo-DataHashtable (ConvertFrom-Json '{"Name":"Example"}') }

    Returns a hashtable with a Name key.

.NOTES
    This private helper is called in the module's scope.
#>
function ConvertTo-DataHashtable {
    [CmdletBinding()]
    [OutputType([hashtable], [object[]])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Value
    )

    if ($null -eq $Value) {
        return $null
    }

    if ($Value -is [array]) {
        $Items = [object[]]::new($Value.Count)

        for ($Index = 0; $Index -lt $Value.Count; $Index++) {
            $Items[$Index] = ConvertTo-DataHashtable -Value $Value[$Index]
        }

        return ,$Items
    }

    if ($Value -is [pscustomobject]) {
        $Result = @{}

        foreach ($Property in $Value.PSObject.Properties) {
            if ($Result.ContainsKey($Property.Name)) {
                throw "JSON contains duplicate case-insensitive key '$($Property.Name)'."
            }

            $Result[$Property.Name] = ConvertTo-DataHashtable -Value $Property.Value
        }

        return $Result
    }

    return $Value
}
