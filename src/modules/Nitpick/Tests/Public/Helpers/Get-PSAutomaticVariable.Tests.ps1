BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1') -Force -ErrorAction Stop
}

Describe 'Get-PSAutomaticVariable' {
    It 'exports the existing automatic and requested preference variable names as unique strings' {
        $Names = @(Get-PSAutomaticVariable)

        $Expected = @(
            '_', 'args', 'Error', 'HOME', 'Host', 'input', 'LASTEXITCODE', 'Matches',
            'MyInvocation', 'NestedPromptLevel', 'null', 'PID', 'PROFILE',
            'PSBoundParameters', 'PSCmdlet', 'PSCommandPath', 'PSEdition', 'PSHome',
            'PSItem', 'PSScriptRoot', 'PSSessionApplicationName',
            'PSSessionConfigurationName', 'PSSessionOption', 'PSUICulture',
            'PSVersionTable', 'PWD', 'ShellId', 'StackTrace', 'this',
            'event', 'eventargs', 'eventsubscriber', 'ExecutionContext', 'false',
            'foreach', 'PSCulture', 'PSDebugContext', 'PSSenderInfo', 'true',
            'ConfirmPreference', 'DebugPreference', 'ErrorActionPreference', 'ErrorView',
            'FormatEnumerationLimit', 'InformationPreference', 'LogCommandHealthEvent',
            'LogCommandLifecycleEvent', 'LogEngineHealthEvent', 'LogEngineLifecycleEvent',
            'LogProviderHealthEvent', 'LogProviderLifecycleEvent', 'MaximumHistoryCount',
            'OFS', 'OutputEncoding', 'ProgressPreference', 'PSDefaultParameterValues',
            'PSEmailServer', 'PSModuleAutoloadingPreference', 'VerbosePreference',
            'WarningPreference', 'WhatIfPreference'
        )

        foreach ($Name in $Expected) {
            $Names | Should -Contain $Name
        }

        @($Names | Where-Object { $_ -isnot [string] }) | Should -BeNullOrEmpty
        @($Names | Select-Object -Unique).Count | Should -Be $Names.Count
        $Names | Should -Not -Contain 'OrdinaryVariable'
    }
}
