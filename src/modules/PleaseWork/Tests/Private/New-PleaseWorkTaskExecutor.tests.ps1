Import-Module "$PSScriptRoot/../../PleaseWork.psd1" -Force

InModuleScope PleaseWork {
    Describe 'New-PleaseWorkTaskExecutor' {
        It 'creates one configured pipeline in a dedicated runspace' {
            $Executor = $null
            $Runspace = $null
            try {
                $Executor = New-PleaseWorkTaskExecutor `
                    -ScriptBlock {
                        param ($InputValue)

                        "$Marker|$InputValue|$($PWD.ProviderPath)"
                    } `
                    -Parameters @{ InputValue = 'parameter' } `
                    -Variables @{ Marker = 'variable' } `
                    -WorkingDirectory $TestDrive
                $Runspace = $Executor.Runspace

                $Executor | Should -BeOfType ([powershell])
                @($Executor.Invoke()) | Should -Be @(
                    "variable|parameter|$((Resolve-Path -LiteralPath $TestDrive).ProviderPath)"
                )
            } finally {
                if ($null -ne $Executor) { $Executor.Dispose() }
                if ($null -ne $Runspace) { $Runspace.Dispose() }
            }
        }

        It 'preserves the default apartment state when none is requested' {
            $Executor = $null
            $Runspace = $null
            try {
                $Executor = New-PleaseWorkTaskExecutor -ScriptBlock {
                    [System.Threading.Thread]::CurrentThread.GetApartmentState().ToString()
                }
                $Runspace = $Executor.Runspace

                @($Executor.Invoke()) | Should -Be @('MTA')
            } finally {
                if ($null -ne $Executor) { $Executor.Dispose() }
                if ($null -ne $Runspace) { $Runspace.Dispose() }
            }
        }

        It 'uses an explicitly requested MTA apartment state' {
            $Executor = $null
            $Runspace = $null
            try {
                $Executor = New-PleaseWorkTaskExecutor `
                    -ApartmentState MTA `
                    -ScriptBlock {
                        [System.Threading.Thread]::CurrentThread.GetApartmentState().ToString()
                    }
                $Runspace = $Executor.Runspace

                @($Executor.Invoke()) | Should -Be @('MTA')
            } finally {
                if ($null -ne $Executor) { $Executor.Dispose() }
                if ($null -ne $Runspace) { $Runspace.Dispose() }
            }
        }

        It 'uses an explicitly requested STA apartment state on Windows' `
            -Skip:(
                [Environment]::OSVersion.Platform -ne
                    [PlatformID]::Win32NT
            ) {
            $Executor = $null
            $Runspace = $null
            try {
                $Executor = New-PleaseWorkTaskExecutor `
                    -ApartmentState STA `
                    -ScriptBlock {
                        [System.Threading.Thread]::CurrentThread.GetApartmentState().ToString()
                    }
                $Runspace = $Executor.Runspace

                @($Executor.Invoke()) | Should -Be @('STA')
            } finally {
                if ($null -ne $Executor) { $Executor.Dispose() }
                if ($null -ne $Runspace) { $Runspace.Dispose() }
            }
        }
    }
}
