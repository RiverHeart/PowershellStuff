<#
.SYNOPSIS
    Finds the Git worktree containing a path.

.DESCRIPTION
    This function finds the root of the Git repository containing a specified path.

    Defaults to the current working directory if no path is specified.

.PARAMETER Path
    Path beneath the repository to inspect.

.PARAMETER GitExecutable
    Path to the Git executable.

.EXAMPLE
    Find the root of the Git repository containing the current directory

    Get-GitRepositoryRoot

.EXAMPLE
    Find the root of the Git repository containing a specific path

    Get-GitRepositoryRoot `
        -Path /path/to/some/thing `
        -GitExecutable /path/to/git
#>
function Get-GitRepositoryRoot {
    [OutputType([string])]
    param(
        [ValidateNotNullOrEmpty()]
        [string] $Path = $PWD,

        [ValidateNotNullOrEmpty()]
        [string] $GitExecutable
    )

    if (-not $GitExecutable) {
        $GitExecutable = (Get-Command git -CommandType Application -ErrorAction Stop).Source
    }

    $OriginalExitCode = $global:LASTEXITCODE
    try {
        $RepositoryRoot = & $GitExecutable -C $Path rev-parse --show-toplevel 2>$null
        if ($LASTEXITCODE -ne 0) {
            return
        }

        Write-Output -InputObject (
            [System.IO.Path]::GetFullPath(([string] $RepositoryRoot).Trim())
        ) -NoEnumerate
    } finally {
        $global:LASTEXITCODE = $OriginalExitCode
    }
}
