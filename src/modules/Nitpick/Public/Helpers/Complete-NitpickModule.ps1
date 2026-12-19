using namespace System
using namespace System.Collections
using namespace System.Management.Automation
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Provides tab completion for module names in PowerShell.
#>
function Complete-NitpickModule {
    [CmdletBinding()]
    [OutputType(
        [System.Management.Automation.CompletionResult],
        [System.Management.Automation.CompletionResult[]]
    )]
    param(
        [string] $CommandName,
        [string] $ParameterName,
        [string] $WordToComplete,
        [CommandAst] $CommandAst,
        [IDictionary] $FakeBoundParameters
    )

    # The results are already alphabetical so no need to sort these.
    $Completions = Get-Module -ListAvailable |
        Where-Object { $_.Name -ilike "*$WordToComplete*" } |
        Sort-Object -Property @(
            {
                # Tie results when no search term is provided to maintain alphabetical order.
                if ([string]::IsNullOrWhiteSpace($WordToComplete)) { 0 }
                # Otherwise, prioritize results that start with the search term.
                else { [int]($_ -inotlike "$WordToComplete*") }
            },
            { $_  <# Always keep deterministic alphabetical ordering. #> }
        ) |
        ForEach-Object {
            $CompletionText = if ($Quote) { $Quote + $_.Name + $Quote  } else { $_.Name }
            [CompletionResult]::new(
                <# Text to insert #> $CompletionText,
                <# Text displayed in the list #> $_.Name,
                <# Result type #> [CompletionResultType]::ParameterValue,
                <# Tooltip #> "Module $($_.Name) ($($_.Version))"
            )
        }

    if ($Completions.Count -gt 0) { return $Completions }
    return $null  # Prevent fallback autocomplete
}
