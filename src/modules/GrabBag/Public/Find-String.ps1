<#
.SYNOPSIS
    Finds a string pattern within the input object, which can be a string or other object types.

.EXAMPLE
    Finds all occurrences of "PATH" in the stringified list of environment variables.

    ls env: | Find-String -Pattern "PATH"
#>
function Find-String {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,ValueFromPipeline)]
        [object] $InputObject,

        [Parameter(Mandatory,Position=0)]
        [string] $Pattern
    )

    process {
        if ($InputObject -is [string]) {
            $InputObject -split "`n" | Select-String -Pattern $Pattern
        } else {
            $InputObject | Out-String -Stream | Select-String -Pattern $Pattern
        }
    }
}
