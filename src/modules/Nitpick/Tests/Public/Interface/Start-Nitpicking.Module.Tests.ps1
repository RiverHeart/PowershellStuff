BeforeAll {
    $NitpickManifestPath = Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1'
    Import-Module -Name $NitpickManifestPath -Force
}

AfterAll {
    Remove-Module -Name Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'Start-Nitpicking Module' {
    BeforeEach {
        InModuleScope Nitpick {
            (Get-NitpickRegistry).Nitpicks.Clear()
        }
        $ModuleName = 'NitpickPathRules' + [guid]::NewGuid().ToString('N')
        $ModuleDirectory = New-Item -Path (Join-Path $TestDrive $ModuleName) -ItemType Directory
        $ScriptModulePath = Join-Path $ModuleDirectory.FullName ($ModuleName + '.psm1')
        $ManifestPath = Join-Path $ModuleDirectory.FullName ($ModuleName + '.psd1')
        Set-Content -LiteralPath $ScriptModulePath -Value @'
function Get-PrivateMessage { 'Custom rule executed.' }
function Test-PathRule {
    param ($ScriptBlockAst)
    New-NitpickFinding -Message (Get-PrivateMessage) -RuleId 'Local/PathRule' `
        -Severity Information -ViolationExtent $ScriptBlockAst.Extent `
        -ScriptPath '<ScriptBlock>' -Explanation 'Test rule.'
}
function Test-HiddenPathRule { param ($ScriptBlockAst) }
function Test-InvalidPathRule { param ($FilePath) }
Export-ModuleMember -Function Test-PathRule, Test-InvalidPathRule
'@
        New-ModuleManifest `
            -Path $ManifestPath `
            -RootModule ($ModuleName + '.psm1') `
            -FunctionsToExport Test-PathRule, Test-InvalidPathRule `
            -ModuleVersion '1.0.0'
    }

    AfterEach {
        InModuleScope Nitpick -Parameters @{
            ModuleNames = @($ModuleName, 'NitpickOtherPathRules', 'NitpickConflictingPathRules')
        } {
            param ($ModuleNames)
            (Get-NitpickRegistry).Nitpicks.Clear()
            Get-Module -All | Where-Object { $_.Name -in $ModuleNames } | Remove-Module -Force
        }
    }

    It 'loads and executes a rule from <Kind> before selector validation' -ForEach @(
        @{ Kind = 'manifest' }
        @{ Kind = 'script module' }
        @{ Kind = 'directory with manifest' }
        @{ Kind = 'directory with script module' }
        @{ Kind = 'relative path' }
    ) {
        $ModulePath = switch ($Kind) {
            'manifest' { $ManifestPath }
            'script module' { $ScriptModulePath }
            'directory with manifest' { $ModuleDirectory.FullName }
            'directory with script module' {
                Remove-Item -LiteralPath $ManifestPath
                $ModuleDirectory.FullName
            }
            'relative path' {
                Push-Location -LiteralPath $TestDrive
                Join-Path (Join-Path '.' $ModuleName) ($ModuleName + '.psd1')
            }
        }
        try {
            $Results = Start-Nitpicking `
                -Script '$Value = 1' `
                -Module $ModulePath `
                -IncludeRule "$ModuleName/PathRule" `
                -Output Object `
                -ErrorAction Stop
        } finally {
            if ($Kind -eq 'relative path') { Pop-Location }
        }

        $Finding = @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' })
        $Finding.Count | Should -Be 1
        $Finding[0].Message | Should -Be 'Custom rule executed.'
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Summary.RuleCount | Should -Be 1
        $Summary.FindingCount | Should -Be 1
        @(Get-Command Test-PathRule -ErrorAction SilentlyContinue) | Should -HaveCount 0
    }

    It 'prefers the directory manifest and respects its export restrictions' {
        New-ModuleManifest -Path $ManifestPath -RootModule ($ModuleName + '.psm1') `
            -FunctionsToExport @() -ModuleVersion '1.0.0'
        {
            Start-Nitpicking -Script {} -Module $ModuleDirectory.FullName -IncludeRule "$ModuleName/PathRule"
        } | Should -Throw "*No Nitpick rules match the IncludeRule selector(s): $ModuleName/PathRule*"
    }

    It 'discovers only exported valid rules and retains additive built-in discovery' {
        $BuiltInRuleCount = @(Find-Nitpick | Where-Object Enabled).Count
        $Results = @(Start-Nitpicking -Script {} -Module $ManifestPath -ConfigData @{} -Output Object)
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Summary.RuleCount | Should -Be ($BuiltInRuleCount + 1)
        @(Get-Nitpick) | Should -HaveCount 0
        @(Get-Nitpick -Name "$ModuleName/HiddenPathRule", "$ModuleName/InvalidPathRule") | Should -HaveCount 0
    }

    It 'supports multiple paths and repeated imports without forcing reloads' {
        $OtherModulePath = Join-Path $TestDrive 'NitpickOtherPathRules.psm1'
        Set-Content -LiteralPath $OtherModulePath -Value @'
function Measure-OtherPathRule { param ($ScriptBlockAst) }
Export-ModuleMember -Function Measure-OtherPathRule
'@
        foreach ($Invocation in 1..2) {
            $Results = @(Start-Nitpicking -Script {} `
                -Module $ManifestPath,$OtherModulePath,$ManifestPath `
                -IncludeRule "$ModuleName/PathRule",'NitpickOtherPathRules/OtherPathRule' -Output Object -ErrorAction Stop)
            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
            $Summary.RuleCount | Should -Be 2
        }
    }

    It 'does not persist path-acquired rules or make them discoverable by default afterward' {
        $null = Start-Nitpicking -Script {} -Module $ManifestPath -IncludeRule "$ModuleName/PathRule" -Output Object
        @(Get-Nitpick) | Should -HaveCount 0
        @(Find-Nitpick -IncludeRule "$ModuleName/PathRule") | Should -HaveCount 0
        {
            Start-Nitpicking -Script {} -IncludeRule "$ModuleName/PathRule" -Output Object -ErrorAction Stop
        } | Should -Throw "*No Nitpick rules match the IncludeRule selector(s): $ModuleName/PathRule*"
    }

    It 'applies include wildcards and exclusions to path-loaded rules' {
        $Results = @(Start-Nitpicking -Script {} -Module $ManifestPath `
            -IncludeRule '*/*Rule','Nitpick/TypeTestWithUnaryNot' -ExcludeRule "$ModuleName/PathRule" -Output Object)
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Summary.RuleCount | Should -Be 1
        @(Get-Nitpick -Name "$ModuleName/PathRule") | Should -HaveCount 0
    }

    It 'does not automatically traverse undeclared nested modules' {
        New-ModuleManifest -Path $ManifestPath -NestedModules ($ModuleName + '.psm1') `
            -FunctionsToExport @() -ModuleVersion '1.0.0'
        {
            Start-Nitpicking -Script {} -Module $ManifestPath `
                -IncludeRule "$ModuleName/PathRule" -ErrorAction Stop
        } | Should -Throw "*No Nitpick rules match the IncludeRule selector(s): $ModuleName/PathRule*"
    }

    It 'validates a module source before reading targets' {
        $MissingPath = Join-Path $TestDrive 'Missing.psm1'
        Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }
        {
            Start-Nitpicking -Script {} -Module $MissingPath `
                -IncludeRule Nitpick/TypeTestWithUnaryNot -ErrorAction Continue
        } | Should -Throw
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'runs built-in rules without optional module sources' {
        $Results = @(Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot -Output Object -ErrorAction Stop)
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Summary.RuleCount | Should -Be 1
    }

    It 'propagates module import errors before target analysis even when built-in rules are selected' {
        Set-Content -LiteralPath $ScriptModulePath -Value 'throw "Rule module import failed."'
        Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }
        {
            Start-Nitpicking -Script {} -Module $ScriptModulePath `
                -IncludeRule Nitpick/TypeTestWithUnaryNot -ErrorAction Continue
        } | Should -Throw '*Rule module import failed*'
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'does not run a previous package when another path exports the same local rule name' {
        $OtherModulePath = Join-Path $TestDrive 'NitpickOtherPathRules.psm1'
        Set-Content -LiteralPath $OtherModulePath -Value @'
function Test-PathRule { param ($ScriptBlockAst) }
Export-ModuleMember -Function Test-PathRule
'@
        $null = Start-Nitpicking -Script {} -Module $ManifestPath -IncludeRule "$ModuleName/PathRule" -Output Object
        $Results = @(Start-Nitpicking -Script {} -Module $OtherModulePath `
            -IncludeRule 'NitpickOtherPathRules/PathRule' -Output Object -ErrorAction Stop)
        $Results | Should -HaveCount 1
        $Results[0].RuleCount | Should -Be 1
        $Results[0].FindingCount | Should -Be 0
        @(Get-Nitpick) | Should -HaveCount 0
    }

    It 'permits the same local rule name from two different package namespaces in one invocation' {
        $OtherModulePath = Join-Path $TestDrive 'NitpickConflictingPathRules.psm1'
        Set-Content -LiteralPath $OtherModulePath -Value @'
function Test-PathRule { param ($ScriptBlockAst) }
Export-ModuleMember -Function Test-PathRule
'@
        $Results = @(Start-Nitpicking -Script {} -Module $ManifestPath,$OtherModulePath `
            -IncludeRule "$ModuleName/PathRule",'NitpickConflictingPathRules/PathRule' -Output Object -ErrorAction Stop)
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Summary.RuleCount | Should -Be 2
        @(Get-Nitpick) | Should -HaveCount 0
    }

    Context 'configuration-declared modules' {
        BeforeEach {
            $ConfigDirectory = New-Item -Path (Join-Path $TestDrive "config-$ModuleName") -ItemType Directory
            $ConfigPath = Join-Path $ConfigDirectory.FullName 'nitpick.psd1'
            $Elsewhere = New-Item -Path (Join-Path $TestDrive "elsewhere-$ModuleName") -ItemType Directory
        }

        It 'acquires a relative configured path from the configuration directory' {
            Set-Content -LiteralPath $ConfigPath -Value "@{ Modules = '..\$ModuleName\$ModuleName.psd1' }"

            Push-Location -LiteralPath $Elsewhere.FullName
            try {
                $Results = @(Start-Nitpicking `
                    -Script '$Value = 1' `
                    -ConfigFile $ConfigPath `
                    -IncludeRule "$ModuleName/PathRule" `
                    -Output Object `
                    -ErrorAction Stop
                )
            } finally {
                Pop-Location
            }

            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
            $Summary.RuleCount | Should -Be 1
            $Summary.FindingCount | Should -Be 1
            @(Get-Nitpick) | Should -HaveCount 0
        }

        It 'combines configured modules with -Module and built-in rules' {
            $OtherModulePath = Join-Path $TestDrive 'NitpickOtherPathRules.psm1'
            Set-Content -LiteralPath $OtherModulePath -Value @'
function Measure-OtherPathRule { param ($ScriptBlockAst) }
Export-ModuleMember -Function Measure-OtherPathRule
'@
            $ConfigData = @{ Modules = @($ManifestPath) }
            $BuiltInRuleCount = @(Find-Nitpick | Where-Object Enabled).Count

            $Results = @(Start-Nitpicking `
                -Script {} `
                -ConfigData $ConfigData `
                -Module $OtherModulePath `
                -Output Object `
                -ErrorAction Stop
            )
            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
            $Summary.RuleCount | Should -Be ($BuiltInRuleCount + 2)

            $Results = @(Start-Nitpicking `
                -Script {} `
                -ConfigData $ConfigData `
                -Module $OtherModulePath `
                -ExcludeRule 'Nitpick/*' `
                -Output Object `
                -ErrorAction Stop
            )
            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
            $Summary.RuleCount | Should -Be 2
        }

        It 'validates configured settings against rules from configured modules' {
            $ConfigData = @{
                Modules = $ManifestPath
                Rules = @{ "$ModuleName/PathRule" = @{ Bogus = 1 } }
            }
            Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }

            {
                Start-Nitpicking -Script {} -ConfigData $ConfigData -ErrorAction Stop
            } | Should -Throw "*unknown setting 'Bogus'*"
            Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
        }
    }
}
