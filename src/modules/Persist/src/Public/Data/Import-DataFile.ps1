using namespace System.IO

<#
.SYNOPSIS
    Loads a JSON or PowerShell data file as a hashtable.

.DESCRIPTION
    Selects the format from the file extension. JSON objects are recursively
    converted to hashtables and array shapes are retained, including in Windows
    PowerShell 5.1. The top-level data must be an object. File, format and
    parsing errors terminate; they are not treated as missing data.

.PARAMETER LiteralPath
    Literal filesystem path to the data file.

.EXAMPLE
    Load the repository's Pester configuration.

    $Configuration = Import-DataFile -LiteralPath '.\pester.json'
    $Configuration.isRoot

    Returns true when run from this repository's root.
#>
function Import-DataFile {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory,ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [ValidateNotNullOrEmpty()]
        [string] $LiteralPath
    )

    process {
        $File = Get-Item -LiteralPath $LiteralPath -Force -ErrorAction Stop

        if ($File -isnot [FileInfo]) {
            throw "Data file '$LiteralPath' must be a filesystem file."
        }

        switch ($File.Extension.ToLowerInvariant()) {
            '.psd1' {
                $Data = Import-PowerShellDataFile -LiteralPath $File.FullName -ErrorAction Stop
            }
            '.json' {
                $Json = [File]::ReadAllText($File.FullName)
                $Value = (ConvertFrom-Json -InputObject "{`"value`":$Json}" -ErrorAction Stop).value

                if ($Value -isnot [pscustomobject]) {
                    throw "JSON data file '$LiteralPath' must contain an object at the root."
                }

                $Data = ConvertTo-DataHashtable -Value $Value
            }
            default {
                throw "Unsupported data file extension '$($File.Extension)' in '$LiteralPath'."
            }
        }

        Write-Output $Data
    }
}
