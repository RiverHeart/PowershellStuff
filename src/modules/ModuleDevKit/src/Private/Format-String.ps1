<#
.SYNOPSIS
    Resolves strings with embedded DateTime expressions.

.DESCRIPTION
    Resolves positional arguments and date formats in marked placeholders.
    Date formats use the date: prefix so unknown identifiers remain unchanged.

.PARAMETER String
    The string containing placeholders.

.PARAMETER StartMarker
    The opening placeholder marker. Defaults to {{.

.PARAMETER EndMarker
    The closing placeholder marker. Defaults to }}.

.PARAMETER PositionalArgs
    Values referenced by zero-based integer placeholders.

.NOTES
    Example run in module scope.

.EXAMPLE
    Print 'Today is 2000-01-01'. Mixes positional arguments with date formatting.

    Format-String '{{0}} is {{datetime:yyyy-MM-dd}}' 'Today' -DateTime ('2000-01-01')
#>
function Format-String {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $String,

        [Parameter(Position = 1,ValueFromRemainingArguments)]
        [object[]] $PositionalArgs,

        [datetime] $DateTime,

        [ValidateNotNullOrEmpty()]
        [string] $StartMarker = '{{',

        [ValidateNotNullOrEmpty()]
        [string] $EndMarker = '}}'
    )

    $Builder = [System.Text.StringBuilder]::new()
    $Position = 0

    $Marker1 = [regex]::Escape($StartMarker)
    $Marker2 = [regex]::Escape($EndMarker)

    if (-not $DateTime) {
        $DateTime = Get-Date
    }

    foreach ($Match in [regex]::Matches($String, "$Marker1(.*?)$Marker2")) {
        $Value = $Match.Groups[1].Value
        $Index = 0
        $IsInt = [int]::TryParse($Value, [ref] $Index)

        [void] $Builder.Append($String, $Position, $Match.Index - $Position)

        if ($IsInt) {
            if ($Index -lt 0 -or $Index -ge $PositionalArgs.Count) {
                Write-Error "Position specifier '$Value' is outside the range of positional arguments ($($PositionalArgs.Count))."
                return
            }
            [void] $Builder.Append($PositionalArgs[$Index].ToString())
        } elseif ($Value.StartsWith('datetime:', [System.StringComparison]::OrdinalIgnoreCase)) {
            $DateTimeFormat = $Value.Substring(9)
            if ($DateTimeFormat.Length -eq 0) {
                Write-Error 'DateTime format cannot be empty.'
                return
            }
            [void] $Builder.Append($DateTime.ToString($DateTimeFormat))
        } else {
            [void] $Builder.Append($Match.Value)
        }

        $Position = $Match.Index + $Match.Length
    }

    [void] $Builder.Append($String, $Position, $String.Length - $Position)

    return $Builder.ToString()
}
