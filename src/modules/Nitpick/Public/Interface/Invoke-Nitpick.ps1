using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Invokes a Nitpick rule against a specified target.

.DESCRIPTION
    Finds the specified Nitpick rule by name and applies it to the provided
    script block or file path. Returns the result of the rule invocation.

.PARAMETER Name
    The name of the Nitpick rule to invoke.

.PARAMETER Script
    The script block to analyze with the specified Nitpick rule.

.PARAMETER Path
    The path to the script file to analyze with the specified Nitpick rule.

.PARAMETER Context
    The context for the Nitpick invocation, including rule behavior settings.

.PARAMETER Recurse
    If specified, enables recursive analysis of nested script blocks.

.EXAMPLE
    Invokes the specified Nitpick rule against a script block.

    Invoke-Nitpick -Name WPF/AvoidBlockingUI -Script { ... }

.EXAMPLE
    Invoke a Nitpick rule against a script file.

    Invoke-Nitpick -Name 'Nitpick/AvoidGlobalVars' -Path 'C:\Scripts\MyScript.ps1'
#>
function Invoke-Nitpick {
    [CmdletBinding(DefaultParameterSetName='ScriptBlockAst')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory,ParameterSetName='ScriptBlockAst')]
        [Nitpick.ScriptBlockAstTransform()]
        [ScriptBlockAst] $Script,

        [Parameter(Mandatory,ParameterSetName='Path')]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [IDictionary] $Context = @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $false }
        },

        [switch] $Recurse
    )

    # Clone the context to avoid modifying the original
    $Context = $Context.Clone()

    if ($Recurse) {
        if ($null -eq $Context.RuleBehavior) {
            $Context.RuleBehavior = @{ SearchNestedScriptBlocks = $true }
        } else {
            $Context.RuleBehavior.SearchNestedScriptBlocks = $true
        }
    }

    $Rules = Get-Nitpick $Name
    $Rules += Find-Nitpick $Name
    $UniqueRules = $Rules | Sort-Object -Property Id -Unique

    if ($UniqueRules.Count -gt 1) {
        $RuleNames = $UniqueRules | ForEach-Object { $_.Id } | Sort-Object -Unique
        Write-Error "Multiple Nitpick rules found for '$Name': $($RuleNames -join ', ')"
        return
    }

    $Rule = $UniqueRules | Select-Object -First 1

    if (-not $Rule) {
        Write-Error "Nitpick rule '$Name' not found."
        return
    }

    $Document = if ($PSCmdlet.ParameterSetName -eq 'Path') {
        New-AstDocument -Path $Path
    } else {
        New-AstDocument -InputObject $Script
    }

    if ($Document.ParseErrors.Count -gt 0) {
        Write-Error "Failed to parse document: $($Document.ParseErrors.Message -join '; ')"
        return
    }

    $Context = New-NitpickInvocationContext `
        -Target $Document `
        -Context $Context

    $Rule.InvokeWithResult($Document, $Context)
}

