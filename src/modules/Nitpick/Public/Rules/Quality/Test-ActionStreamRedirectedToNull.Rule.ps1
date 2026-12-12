using namespace System.Collections
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Detects action streams redirected to $null on PowerShell commands.

.DESCRIPTION
    PowerShell commands can use the corresponding -WarningAction or -ErrorAction
    parameter to suppress an action stream at the command boundary. Redirecting
    the stream to $null can remain observable by hosts and test instrumentation.

    This rule is diagnostic-only because the corresponding action parameter can
    change command behavior. Tests may instead mock Write-Warning or Write-Error
    when their invocation is the behavior under test.
    Standalone native findings use
    Nitpick/ActionStreamRedirectedToNull. Coordinated execution
    replaces that identity with the executing descriptor's ID.

.PARAMETER ScriptBlockAst
    The parsed target to inspect.

.PARAMETER Context
    Optional invocation data. RuleBehavior.SearchNestedScriptBlocks controls traversal.
    Without this setting, traversal is scope-local.

.PARAMETER Details
    Returns rule metadata instead of findings.

.EXAMPLE
    Test-ActionStreamRedirectedToNull -ScriptBlockAst (
        [scriptblock]::Create("Write-Warning 'message' 3>`$null").Ast
    )
#>
function Test-ActionStreamRedirectedToNull {
    [CmdletBinding(DefaultParameterSetName = 'ScriptBlockAst')]
    [OutputType('NitpickFinding', 'PSCustomObject')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'ScriptBlockAst')]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst] $ScriptBlockAst,

        [Parameter(ParameterSetName = 'ScriptBlockAst')]
        [IDictionary] $Context,

        [Parameter(Mandatory, ParameterSetName = 'Details')]
        [switch] $Details
    )

    $Command = $PSCmdlet.MyInvocation.MyCommand
    $RuleName = if ($Command.Noun) { $Command.Noun } else { $Command.Name }
    $RuleId = "Nitpick/$RuleName"
    $Metadata = [pscustomobject]@{
        Name = $RuleName
        CommandName = $Command.Name
        Category = 'Quality'
        Description = 'Detects an action stream redirected to $null when the command supports the corresponding action parameter.'
        Severity = 'Information'
        Explanation = (
            'A corresponding action parameter suppresses the stream at the command boundary, ' +
            'while redirecting the stream to $null can remain observable to hosts and test instrumentation.'
        )
    }

    if ($Details) { return $Metadata }

    $Behavior = $Context.RuleBehavior
    $ShouldRecurse =
        if ($null -eq $Behavior.SearchNestedScriptBlocks) { $false }
        else { $Behavior.SearchNestedScriptBlocks }

    $Redirections = $ScriptBlockAst.FindAll({
        param($Node)

        $Node -is [FileRedirectionAst] -and
            $Node.FromStream -in 'Error', 'Warning' -and
            $Node.Location -is [VariableExpressionAst] -and
            $Node.Location.VariablePath.UserPath -eq 'null'
    }, $ShouldRecurse)

    $CommandActionSupport = @{}

    foreach ($Redirection in $Redirections) {
        $ParentCommand = $Redirection.Parent
        if ($ParentCommand -isnot [CommandAst] -or
            $ParentCommand.InvocationOperator -ne [TokenKind]::Unknown
        ) {
            continue
        }

        $CommandName = $ParentCommand.GetCommandName()
        if ([string]::IsNullOrWhiteSpace($CommandName)) { continue }

        $ActionParameter = if ($Redirection.FromStream -eq 'Warning') {
            'WarningAction'
        } else {
            'ErrorAction'
        }

        $CacheKey = "$CommandName`0$ActionParameter"

        if (-not $CommandActionSupport.ContainsKey($CacheKey)) {
            $SupportsAction = $false
            foreach ($ResolvedCommand in @(Get-Command -Name $CommandName -ErrorAction SilentlyContinue)) {
                while ($ResolvedCommand -is [System.Management.Automation.AliasInfo] -and
                    $ResolvedCommand.ResolvedCommand
                ) {
                    $ResolvedCommand = $ResolvedCommand.ResolvedCommand
                }

                if ($null -ne $ResolvedCommand.Parameters -and
                    $ResolvedCommand.Parameters.ContainsKey($ActionParameter)
                ) {
                    $SupportsAction = $true
                    break
                }
            }

            $CommandActionSupport[$CacheKey] = $SupportsAction
        }

        if (-not $CommandActionSupport[$CacheKey]) { continue }

        $FilePath = if ($Redirection.Extent.File) {
            $Redirection.Extent.File
        } else {
            '<ScriptBlock>'
        }

        $WriterName = if ($ActionParameter -eq 'WarningAction') {
            'Write-Warning'
        } else {
            'Write-Error'
        }

        $TestingHint = if ($CommandName -ieq $WriterName) {
            " When testing its invocation, mock $WriterName instead."
        } else {
            ''
        }

        New-NitpickFinding `
            -RuleId $RuleId `
            -Message ((
                "The {0} stream from PowerShell command '{1}' is redirected to `$null. " +
                "Consider '-{2} SilentlyContinue' to suppress it at the command boundary.{3}"
            ) -f $Redirection.FromStream.ToString().ToLowerInvariant(), $CommandName,
                $ActionParameter, $TestingHint) `
            -ViolationExtent $Redirection.Extent `
            -Severity $Metadata.Severity `
            -ScriptPath $FilePath `
            -Explanation $Metadata.Explanation
    }
}
