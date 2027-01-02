using namespace System.IO
using namespace System.Security
using namespace System.Text

<#
.SYNOPSIS
    Creates a two-part, GitHub-style SVG status badge.

.DESCRIPTION
    Generates a self-contained SVG badge with configurable left and right labels.
    The dimensions are calculated from the labels so the badge does not need a
    separate image library or network service.

.PARAMETER Thing
    The text displayed in the left segment of the badge.

.PARAMETER Status
    The text displayed in the right segment of the badge.

.PARAMETER Color
    The fill color for the right segment. Accepts a six-digit hex color or one
    of the common Shields badge color names.

.PARAMETER Path
    An optional output path. When omitted, the SVG markup is written to the
    pipeline.

.EXAMPLE
    Create a .github\badges\ai-disclosure.svg containing the requested badge.

    $Params = @{
        Thing = 'AI Disclosure'
        Status = 'ai-assisted-human-reviewed'
        Color = '#dfb317'
        Path = '.github\badges\ai-disclosure.svg'
    }
    & .\tools\New-StatusBadge.ps1 @Params

.EXAMPLE
    Write an SVG badge for "Build | passing" to the pipeline.

    & .\tools\New-StatusBadge.ps1 -Thing 'Build' -Status 'passing' -Color green
#>
function New-StatusBadge {
    [CmdletBinding()]
    [OutputType([string], [IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Thing,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Status,

        [ValidateScript({
            $_ -match '^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$' -or
            $_ -in @('brightgreen', 'green', 'yellow', 'orange', 'red', 'blue', 'lightgrey', 'grey')
        })]
        [string] $Color = '#4c1',

        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    $ColorMap = @{
        brightgreen = '#4c1'
        green = '#97ca00'
        yellow = '#dfb317'
        orange = '#fe7d37'
        red = '#e05d44'
        blue = '#007ec6'
        fadedblue = '#4341ab'
        purple = '#7341ab'
        lightgrey = '#9f9f9f'
        grey = '#555'
    }

    if ($ColorMap.ContainsKey($Color)) {
        $Color = $ColorMap[$Color]
    }

    $EscapedThing = [SecurityElement]::Escape($Thing)
    $EscapedStatus = [SecurityElement]::Escape($Status)
    $EscapedTitle = [SecurityElement]::Escape("${Thing}: ${Status}")

    $ThingWidth = [int]([math]::Ceiling(($Thing.Length * 6.5) + 12))
    $StatusWidth = [int]([math]::Ceiling(($Status.Length * 6.5) + 12))
    $Width = $ThingWidth + $StatusWidth
    $ThingCenter = [math]::Round($ThingWidth / 2, 2)
    $StatusCenter = [math]::Round($ThingWidth + ($StatusWidth / 2), 2)

    $Svg = @"
<svg xmlns="http://www.w3.org/2000/svg" width="$Width" height="20" role="img" aria-labelledby="badge-title">
<title id="badge-title">$EscapedTitle</title>
<linearGradient id="badge-shading" x2="0" y2="100%">
    <stop offset="0" stop-color="#fff" stop-opacity=".1"/>
    <stop offset="1" stop-opacity=".1"/>
</linearGradient>
<clipPath id="badge-rounding">
    <rect width="$Width" height="20" rx="4"/>
</clipPath>
<g clip-path="url(#badge-rounding)">
    <rect width="$ThingWidth" height="20" fill="#555"/>
    <rect x="$ThingWidth" width="$StatusWidth" height="20" fill="$Color"/>
    <rect width="$Width" height="20" fill="url(#badge-shading)"/>
</g>
<g fill="#fff" text-anchor="middle" font-family="Verdana,DejaVu Sans,sans-serif" font-size="11">
    <text x="$ThingCenter" y="15" fill="#010101" fill-opacity=".3">$EscapedThing</text>
    <text x="$ThingCenter" y="14">$EscapedThing</text>
    <text x="$StatusCenter" y="15" fill="#010101" fill-opacity=".3">$EscapedStatus</text>
    <text x="$StatusCenter" y="14">$EscapedStatus</text>
</g>
</svg>
"@

    if (-not $PSBoundParameters.ContainsKey('Path')) {
        Write-Output $Svg
        return
    }

    $FullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $ParentPath = [Path]::GetDirectoryName($FullPath)

    if (-not (Test-Path -LiteralPath $ParentPath -PathType Container)) {
        New-Item -ItemType Directory -Path $ParentPath -Force | Out-Null
    }

    $Encoding = [UTF8Encoding]::new($false)
    [File]::WriteAllText($FullPath, $Svg, $Encoding)

    Write-Output (Get-Item -LiteralPath $FullPath)
}
