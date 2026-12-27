using namespace System.IO

if (-not ('FileSystemScanner' -as [type])) {
    $FileSystemScannerCode = Get-Content "$PSScriptRoot\FileSystemScanner_$PSEdition.cs" -Raw
    Add-Type -TypeDefinition $FileSystemScannerCode -ErrorAction Stop
}

<#
.SYNOPSIS
    Searches the file system starting from a specified path.

.DESCRIPTION
    Uses the FileSystemScanner class to search for files and directories
    based on the provided predicate and options.

.PARAMETER Path
    The starting path for the search.

.PARAMETER Predicate
    A script block that is called for each item. Should return $true for items to include.

.PARAMETER AttributesToSkip
    File attributes to skip during the search.

.PARAMETER BufferSize
    The buffer size to use for scanning.

.PARAMETER Recurse
    Switch to enable recursive search.

.PARAMETER IgnoreInaccessible
    Switch to ignore inaccessible files and directories.

.PARAMETER CaseSensitive
    Switch to enable case-sensitive matching.

.PARAMETER Hidden
    Switch to include hidden items in the search.

.NOTES
    WORK IN PROGRESS:
        This doesn't work right now but I'm committing it anyway for future reference.
#>
function Search-FileSystem {
    param(
        [string] $Directory = '.',
        [ScriptBlock] $Predicate,

        [Parameter(HelpMessage = "Specify the file attributes to skip during the search.")]
        [FileAttributes] $AttributesToSkip = [FileAttributes]::Hidden,

        [int] $BufferSize,

        [switch] $Recurse,
        [switch] $IgnoreInaccessible,
        [switch] $CaseSensitive,
        [switch] $Hidden
    )

    # Remove Hidden attribute from AttributesToSkip if Hidden switch is specified
    if ($Hidden -and $AttributesToSkip.HasFlag([FileAttributes]::Hidden)) {
        $AttributesToSkip = $AttributesToSkip -bxor [FileAttributes]::Hidden
    }

    [EnumerationOptions] $Options = [EnumerationOptions]::new()

    if ($AttributesToSkip) { $Options.AttributesToSkip = $AttributesToSkip }
    if ($Recurse) { $Options.RecurseSubdirectories = $true }
    if ($IgnoreInaccessible) { $Options.IgnoreInaccessible = $true }

    $Options.MatchCasing =
        if ($CaseSensitive) { [MatchCasing]::CaseSensitive }
        else { [MatchCasing]::PlatformDefault }

    if ($BufferSize) { $Options.BufferSize = $BufferSize }

    if ($Predicate -and $PSEdition -eq 'Core') {
        # ReadOnlySpan doesn't exist in Desktop so delay evaluation till runtime.
        $ScannerPredicate = New-Object 'System.Func[ReadOnlySpan[char], bool]' ($Predicate) -ErrorAction Stop
    } elseif ($Predicate) {
        # The Desktop edition can use a regular Func[string, bool] since ReadOnlySpan doesn't exist.
        $ScannerPredicate = New-Object 'System.Func[string, bool]' ($Predicate) -ErrorAction Stop
    } else {
        $ScannerPredicate = $null
    }

    return [FileSystemScanner]::Scan($Directory, $ScannerPredicate, $Options)
}
