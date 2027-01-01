<#
.SYNOPSIS
    Returns the names of PowerShell automatic and preference variables.

.DESCRIPTION
    Returns a static set of names used by Nitpick rules, including variables
    available only in certain PowerShell versions or contexts. The output
    contains names without the dollar sign, not current variable values.

.EXAMPLE
    Get-PSAutomaticVariable | Where-Object { $_ -eq 'ErrorActionPreference' }

    Returns ErrorActionPreference.
#>
function Get-PSAutomaticVariable {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $Names = @(
        '_'
        'Args'
        'ConfirmPreference'
        'DebugPreference'
        'Error'
        'ErrorActionPreference'
        'ErrorView'
        'Event'
        'EventArgs'
        'EventSubscriber'
        'ExecutionContext'
        'False'
        'ForEach'
        'FormatEnumerationLimit'
        'HOME'
        'Host'
        'InformationPreference'
        'Input'
        'LASTEXITCODE'
        'LogCommandHealthEvent'
        'LogCommandLifecycleEvent'
        'LogEngineHealthEvent'
        'LogEngineLifecycleEvent'
        'LogProviderHealthEvent'
        'LogProviderLifecycleEvent'
        'Matches'
        'MaximumHistoryCount'
        'MyInvocation'
        'NestedPromptLevel'
        'Null'
        'OFS'
        'OutputEncoding'
        'PID'
        'Profile'
        'ProgressPreference'
        'PSBoundParameters'
        'PSCmdlet'
        'PSCommandPath'
        'PSCulture'
        'PSDebugContext'
        'PSDefaultParameterValues'
        'PSEdition'
        'PSEmailServer'
        'PSHOME'
        'PSItem'
        'PSModuleAutoloadingPreference'
        'PSScriptRoot'
        'PSSenderInfo'
        'PSSessionApplicationName'
        'PSSessionConfigurationName'
        'PSSessionOption'
        'PSUICulture'
        'PSVersionTable'
        'PWD'
        'ShellId'
        'StackTrace'
        'This'
        'True'
        'VerbosePreference'
        'WarningPreference'
        'WhatIfPreference'
    )

    Write-Output $Names
}
