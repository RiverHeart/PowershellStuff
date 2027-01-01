BeforeAll {
    Import-Module "$PSScriptRoot/../../../Nitpick.psd1"
    . "$PSScriptRoot\..\..\Support\RuleDiscoveryFixture.ps1"
    $NoEligibleRuleMessage = 'No eligible Nitpick rules remain after exclusions, enablement, ' +
        'and editor-mode filtering.'
}

BeforeDiscovery {
    $SeverityRanks = @{
        Information = 0
        Warning = 1
        Error = 2
    }
    $SeverityThresholdCases = foreach ($ErrorOn in 'Information', 'Warning', 'Error') {
        foreach ($FindingSeverity in 'Information', 'Warning', 'Error') {
            @{
                ErrorOn = $ErrorOn
                FindingSeverity = $FindingSeverity
                ShouldError = $SeverityRanks[$FindingSeverity] -ge $SeverityRanks[$ErrorOn]
            }
        }
    }
}

Describe 'Start-Nitpicking' {
    BeforeEach {
        InModuleScope Nitpick {
            (Get-NitpickRegistry).Nitpicks.Clear()
        }

        $RuleDiscovery.UseRealDiscovery = $false
        $RuleDiscovery.Rules = $BuiltInRuleFixture

        $SelectionFixture = $null
    }

    AfterEach {
        if ($SelectionFixture) {
            Remove-Item -LiteralPath $SelectionFixture -Recurse -Force
        }
    }

    AfterAll {
        InModuleScope Nitpick {
            (Get-NitpickRegistry).Nitpicks.Clear()
        }
    }

    It 'binds script input to Nitpick and consumer commands in successive runspaces' {
        $ModulePath = Join-Path $PSScriptRoot '..\..\..\Nitpick.psd1'
        $RuleId = 'Nitpick/TypeTestWithUnaryNot'

        foreach ($Run in 1..2) {
            $Pipeline = [powershell]::Create()

            try {
                [void] $Pipeline.AddScript({
                    param ($ModulePath, $RuleId)

                    $ErrorActionPreference = 'Stop'
                    $ProgressPreference = 'SilentlyContinue'
                    Import-Module $ModulePath

                    function Get-ExampleScriptAst {
                        param(
                            [Nitpick.ScriptBlockAstTransform()]
                            [System.Management.Automation.Language.ScriptBlockAst] $Script
                        )

                        return $Script
                    }

                    $Text = '-not ($Value -is [int])'

                    $ScriptInputs = @(
                        $Text
                        [scriptblock]::Create($Text)
                        [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref] $null, [ref] $null)
                    )

                    foreach ($ScriptInput in $ScriptInputs) {
                        $ConsumerAst = Get-ExampleScriptAst -Script $ScriptInput
                        if ($ConsumerAst.Extent.Text -cne $Text) {
                            throw 'The consumer command did not receive the expected AST.'
                        }

                        Start-Nitpicking -Script $ScriptInput -IncludeRule $RuleId -Output Object -NoSummary
                        $Invocation = Invoke-Nitpick -Script $ScriptInput -Name $RuleId
                        Write-Output $Invocation.Results
                    }
                }).AddArgument($ModulePath).AddArgument($RuleId)

                $Findings = @($Pipeline.Invoke())
                $Findings | Should -HaveCount 6 -Because "all inputs should bind in runspace $Run"
                $Findings.RuleId | ForEach-Object { $_ | Should -Be $RuleId }
            } finally {
                $Pipeline.Dispose()
            }
        }
    }

    It 'selects registered and built-in rules by category with wildcard matching' {
        $RuleDiscovery.UseRealDiscovery = $true
        Register-Nitpick -Name FormattingFixture -Category Formatting -Source Tests -Callable {
            param ($ScriptBlockAst)
            New-NitpickFinding -RuleId 'Local/FormattingFixture' -Message 'Selected' `
                -ViolationExtent $ScriptBlockAst.Extent -Severity Information `
                -ScriptPath '<ScriptBlock>' -Explanation 'Verifies category selection.'
        }
        Register-Nitpick -Name StyleFixture -Category Style -Source Tests -Callable {
            param ($ScriptBlockAst)
            New-NitpickFinding -RuleId 'Local/StyleFixture' -Message 'Not selected' `
                -ViolationExtent $ScriptBlockAst.Extent -Severity Information `
                -ScriptPath '<ScriptBlock>' -Explanation 'Verifies category selection.'
        }

        $Results = @(Start-Nitpicking -Script '$Value = 1  ' -Category 'Format*' `
            -IncludeRule 'Local/*',Nitpick/TrailingWhitespace -Output Object -ErrorAction Stop)
        $Findings = @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' })
        $Findings | Should -HaveCount 2
        $Findings.RuleId | Should -Contain 'Local/FormattingFixture'
        $Findings.RuleId | Should -Contain 'Nitpick/TrailingWhitespace'
    }

    It 'excludes matching categories and retains other selected rules: <Case>' -ForEach @(
        @{ Case = 'exclusion alone'; Category = $null; Exclude = @('fOrMaT*'); Expected = 'Nitpick/TypeTestWithUnaryNot' }
        @{ Case = 'exclusion after inclusion'; Category = @('Style', 'Formatting'); Exclude = @('ST*', 'Missing*'); Expected = 'Nitpick/TrailingWhitespace' }
        @{ Case = 'unmatched exclusion'; Category = @('Formatting'); Exclude = @('Missing*'); Expected = 'Nitpick/TrailingWhitespace' }
    ) {
        $Results = @(Start-Nitpicking -Script ("-not (`$Value -is [int])`n" + '$Value = 1  ') `
            -IncludeRule Nitpick/TypeTestWithUnaryNot,Nitpick/TrailingWhitespace `
            -Category $Category -ExcludeCategory $Exclude -Output Object -NoSummary -ErrorAction Stop)

        $Findings = @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' })
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be $Expected
    }

    It 'terminates before reading targets when category exclusions remove every rule' {
        Mock New-AstDocument -ModuleName Nitpick { throw 'Targets must not be parsed.' }

        {
            Start-Nitpicking -Script '$Value = 1' -ExcludeCategory '*' -ErrorAction Stop
        } | Should -Throw '*No eligible Nitpick rules remain*category*'

        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'rejects Format combined with <Parameter>' -ForEach @(
        @{ Parameter = 'Category'; Arguments = @{ Category = 'Formatting' } }
        @{ Parameter = 'ExcludeCategory'; Arguments = @{ ExcludeCategory = 'Style' } }
        @{ Parameter = 'FixMode'; Arguments = @{ FixMode = 'Apply' } }
    ) {
        { Start-Nitpicking -Script '$x = 1' -Format @Arguments } |
            Should -Throw 'Format cannot be combined with Category, ExcludeCategory, or FixMode.'
    }

    It 'applies Formatting fixes without applying Style fixes and is idempotent' {
        $RuleDiscovery.UseRealDiscovery = $true
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        $Path = Join-Path $TestDrive 'Format.ps1'
        $Source = 'if (! $true) {' + "`r`n    Write-Output 1 #detail`r`n}" + "`r`n" + '$Value = 1  '
        $Expected = 'if (! $true) {' + "`r`n    Write-Output 1  # detail`r`n}`r`n`r`n" + '$Value = 1'
        [System.IO.File]::WriteAllText($Path, $Source)

        $null = @(Start-Nitpicking -Path $Path -Format -Output Object -Confirm:$false -ErrorAction Stop)
        [System.IO.File]::ReadAllText($Path) | Should -BeExactly $Expected
        $null = @(Start-Nitpicking -Path $Path -Format -Output Object -Confirm:$false -ErrorAction Stop)
        [System.IO.File]::ReadAllText($Path) | Should -BeExactly $Expected
    }

    It 'previews Format corrections under WhatIf without writing' {
        $RuleDiscovery.UseRealDiscovery = $true
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        $Path = Join-Path $TestDrive 'Format.ps1'
        $Source = '$Value = 1  '
        [System.IO.File]::WriteAllText($Path, $Source)

        $PreviousQuietWhatIf = $env:WHATIF__QUIET
        try {
            $env:WHATIF__QUIET = $true
            $Results = @(Start-Nitpicking -Path $Path -Format -Output Object -WhatIf -ErrorAction Stop)
        } finally {
            $env:WHATIF__QUIET = $PreviousQuietWhatIf
        }
        $Correction = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Correction.Proposal.AcceptedCorrections | Should -HaveCount 1
        [System.IO.File]::ReadAllText($Path) | Should -BeExactly $Source
    }

    It 'terminates before reading targets for an unmatched selector: <Selector>, FixMode: <FixMode>' -ForEach @(
        @{ Selector = 'Test-TypeTestWithUnaryNot'; FixMode = 'Off' }
        @{ Selector = 'MissingRule'; FixMode = 'Off' }
        @{ Selector = 'MissingRule'; FixMode = 'Apply' }
    ) {
        Mock Get-ChildItem -ModuleName Nitpick { throw 'Targets must not be enumerated.' }
        Mock New-AstDocument -ModuleName Nitpick { throw 'Targets must not be parsed.' }
        Mock Save-AstDocument -ModuleName Nitpick { throw 'Targets must not be written.' }

        {
            Start-Nitpicking `
                -Path $TestDrive `
                -IncludeRule $Selector `
                -FixMode $FixMode `
                -Output Object `
                -ErrorAction Continue
        } | Should -Throw "*No Nitpick rules match the IncludeRule selector(s): $Selector.*"

        Should -Invoke Get-ChildItem -ModuleName Nitpick -Times 0 -Exactly -Scope It
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
        Should -Invoke Save-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'reports every unmatched selector rather than executing a partial rule set' {
        $RuleDiscovery.Rules = @()
        Register-Nitpick -Name SelectionMatch -Source Tests -Callable {
            param ($ScriptBlockAst)
            throw 'The valid rule must not run.'
        }
        Mock New-AstDocument -ModuleName Nitpick { throw 'Targets must not be parsed.' }
        $Output = [System.Collections.Generic.List[object]]::new()

        {
            Start-Nitpicking -Script {} -ConfigData @{} `
                -IncludeRule 'Local/SelectionMatch',MissingRule,AnotherMissingRule,'Local/Missing*' -Output Object |
                ForEach-Object { $Output.Add($_) }
        } | Should -Throw '*No Nitpick rules match the IncludeRule selector(s): MissingRule, AnotherMissingRule.*'

        $Output | Should -HaveCount 0
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'accepts matching wildcard, case-insensitive, and overlapping selectors' {
        $RuleDiscovery.Rules = @()
        Register-Nitpick -Name SelectionMatch -Source Tests -Callable {
            param ($ScriptBlockAst)
            New-NitpickFinding -RuleId 'Local/SelectionMatch' -Message 'Selected' `
                -ViolationExtent $ScriptBlockAst.Extent -Severity Information `
                -ScriptPath '<ScriptBlock>' -Explanation 'Verifies selection.'
        }

        $SelectorSets = @(
            @{ Selectors = @('local/selectionmatch') }
            @{ Selectors = @('Local/Selection*') }
            @{ Selectors = @('local/selectionmatch', 'Local/Selection*', 'Local/Missing*') }
        )
        foreach ($SelectorSet in $SelectorSets) {
            $Summary = Start-Nitpicking `
                -Script '$Value = 1' `
                -ConfigData @{} `
                -IncludeRule $SelectorSet.Selectors `
                -Output Object `
                -ErrorAction Stop |
                Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

            $Summary.RuleCount | Should -Be 1
            $Summary.FindingCount | Should -Be 1
        }
    }

    It 'does ordinary lint without invoking target correction or emitting an envelope when FixMode is omitted' {
        Mock Resolve-NitpickTargetCorrection -ModuleName Nitpick { throw 'Lint must not resolve corrections.' }

        $Results = @(Start-Nitpicking -Script '-not ($Value -is [int])' `
            -IncludeRule Nitpick/TypeTestWithUnaryNot -Output Object -ErrorAction Stop)

        @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' }) | Should -HaveCount 1
        @($Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }) | Should -HaveCount 0
        Should -Invoke Resolve-NitpickTargetCorrection -ModuleName Nitpick -Times 0 -Exactly
    }

    It 'terminates when wildcard rule selection leaves no eligible rules' {
        $RuleDiscovery.Rules = @()
        Register-Nitpick -Name SelectionMatch -Source Tests -Callable { param ($ScriptBlockAst) }

        {
            Start-Nitpicking -Script {} -ConfigData @{} -IncludeRule 'Local/Missing*' -ErrorAction Continue
        } | Should -Throw "No Nitpick rules match the IncludeRule selector(s): Local/Missing*.*"
    }

    It 'allows an unmatched rule wildcard alongside a matching rule wildcard' {
        $RuleDiscovery.Rules = @()
        Register-Nitpick -Name SelectionMatch -Source Tests -Callable { param ($ScriptBlockAst) }

        $Results = @(Start-Nitpicking -Script {} -ConfigData @{} `
            -IncludeRule 'Local/Selection*','Local/Missing*' -Output Object)
        $Results | Should -HaveCount 1
        $Results[0].RuleCount | Should -Be 1
    }

    It 'terminates for a missing literal path before processing valid piped paths' {
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        $Valid = Join-Path $TestDrive 'Valid.ps1'
        Set-Content -LiteralPath $Valid -Value '$Value = 1'

        Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }
        Mock Save-AstDocument -ModuleName Nitpick { throw 'Fixes must not start.' }
        {
            @($Valid, (Join-Path $TestDrive 'Missing.ps1')) |
                Start-Nitpicking `
                    -IncludeRule Nitpick/TypeTestWithUnaryNot `
                    -FixMode Apply `
                    -Output Object `
                    -ErrorAction Continue
        } | Should -Throw

        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
        Should -Invoke Save-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'allows empty directories and wildcard paths alongside valid piped paths' {
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        $Empty = New-Item -Path (Join-Path $TestDrive 'Empty') -ItemType Directory
        $Valid = Join-Path $TestDrive 'Valid.ps1'
        Set-Content -LiteralPath $Valid -Value '$Value = 1'
        $Results = @(
            @($Empty.FullName, (Join-Path $TestDrive 'Missing*.ps1'), $Valid) |
                Start-Nitpicking -IncludeRule Nitpick/TypeTestWithUnaryNot -Output Object -ErrorAction Stop
        )
        $Results | Should -HaveCount 1
        $Results[0].TargetCount | Should -Be 1
    }

    It 'does nothing when the pipeline supplies no paths' {
        Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }
        $Output = [System.Collections.Generic.List[object]]::new()

        {
            @() | Start-Nitpicking -IncludeRule Nitpick/TypeTestWithUnaryNot -Output Object -ErrorAction Stop |
                ForEach-Object { $Output.Add($_) }
        } | Should -Not -Throw

        $Output | Should -HaveCount 0
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'still rejects a piped path that resolves to no files' {
        {
            (Join-Path $TestDrive 'Missing*.ps1') |
                Start-Nitpicking -IncludeRule Nitpick/TypeTestWithUnaryNot -ErrorAction Stop
        } | Should -Throw 'No file targets remain*'
    }

    It 'analyzes the current directory when invoked without a path' {
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        Set-Content -LiteralPath (Join-Path $TestDrive 'Valid.ps1') -Value '$Value = 1'

        Push-Location $TestDrive
        try {
            $Results = @(Start-Nitpicking -IncludeRule Nitpick/TypeTestWithUnaryNot -Output Object -ErrorAction Stop)
        } finally {
            Pop-Location
        }

        $Results | Should -HaveCount 1
        $Results[0].TargetCount | Should -Be 1
    }

    It 'terminates without a summary when no files remain: <Mode>' -ForEach @(
        @{ Mode = 'empty directory' }
        @{ Mode = 'unmatched wildcard' }
        @{ Mode = 'filter' }
        @{ Mode = 'include' }
        @{ Mode = 'exclude' }
        @{ Mode = 'directory named like a script' }
    ) {
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        $Parameters = @{ Path = $TestDrive; IncludeRule = 'Nitpick/TypeTestWithUnaryNot'; Output = 'Object' }
        if ($Mode -eq 'directory named like a script') {
            $null = New-Item -Path (Join-Path $TestDrive 'Fake.ps1') -ItemType Directory
        } elseif ($Mode -ne 'empty directory' -and $Mode -ne 'unmatched wildcard') {
            Set-Content -LiteralPath (Join-Path $TestDrive 'Valid.ps1') -Value '$Value = 1'
        }
        switch ($Mode) {
            'unmatched wildcard' { $Parameters.Path = Join-Path $TestDrive 'Missing*.ps1' }
            'filter' { $Parameters.Filter = '*.psm1' }
            'include' { $Parameters.IncludePath = '*Missing*' }
            'exclude' { $Parameters.ExcludePath = '*' }
        }
        Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }
        $Output = [System.Collections.Generic.List[object]]::new()
        {
            Start-Nitpicking @Parameters | ForEach-Object { $Output.Add($_) }
        } | Should -Throw 'No file targets remain*'
        $Output | Should -HaveCount 0
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'validates literal include paths across the invocation before exclusions' {
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        $First = Join-Path $TestDrive 'First.ps1'
        $Second = Join-Path $TestDrive 'Second.ps1'
        Set-Content -LiteralPath $First -Value '$Value = 1'
        Set-Content -LiteralPath $Second -Value '$Value = 2'
        $Results = @(
            @($First, $Second) | Start-Nitpicking -IncludeRule Nitpick/TypeTestWithUnaryNot `
                -IncludePath $First,$Second,'*Missing*' -ExcludePath $First,'*Absent*' -Output Object
        )
        $Results | Should -HaveCount 1
        $Results[0].TargetCount | Should -Be 1
    }

    It 'rejects unmatched literal include paths even when other files match' {
        $TestDrive = (New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $SelectionFixture = $TestDrive
        $Valid = Join-Path $TestDrive 'Valid.ps1'
        $Missing = Join-Path $TestDrive 'Missing.ps1'
        Set-Content -LiteralPath $Valid -Value '$Value = 1'
        Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }
        {
            Start-Nitpicking -Path $TestDrive -IncludeRule Nitpick/TypeTestWithUnaryNot `
                -IncludePath $Valid,$Missing -Output Object
        } | Should -Throw '*No file targets match the literal IncludePath selector(s):*Missing.ps1*'
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'does not apply file-target requirements to in-memory scripts' {
        $Results = @(Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -IncludePath 'Missing.ps1' -ExcludePath '*' -Output Object)
        $Results | Should -HaveCount 1
        $Results[0].TargetCount | Should -Be 1
    }

    It 'validates known include selectors before applying exclusions' {
        $RuleDiscovery.Rules = @()
        Register-Nitpick -Name ExcludedRule -Source Tests -Callable {
            param ($ScriptBlockAst)
            throw 'The excluded rule must not run.'
        }
        Register-Nitpick -Name IncludedRule -Source Tests -Callable {
            param ($ScriptBlockAst)
            New-NitpickFinding -RuleId 'Local/IncludedRule' -Message 'Selected' `
                -ViolationExtent $ScriptBlockAst.Extent -Severity Information `
                -ScriptPath '<ScriptBlock>' -Explanation 'Verifies selection.'
        }

        $Results = @(Start-Nitpicking -Script '$Value = 1' -ConfigData @{} `
            -IncludeRule Local/ExcludedRule,Local/IncludedRule `
            -ExcludeRule 'Local/Excluded*','Local/Missing*' -Output Object -ErrorAction Stop)
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Summary.RuleCount | Should -Be 1
        $Summary.FindingCount | Should -Be 1
        ($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' }).RuleId |
            Should -Be 'Local/IncludedRule'
    }

    It 'terminates when exclusions remove every selected rule' {
        Mock New-AstDocument -ModuleName Nitpick { throw 'Targets must not be parsed.' }

        {
            Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot -ExcludeRule '*' -ErrorAction Continue
        } | Should -Throw $NoEligibleRuleMessage

        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'terminates when no rules are discoverable or registered' {
        $RuleDiscovery.Rules = @()
        Mock New-AstDocument -ModuleName Nitpick { throw 'Targets must not be parsed.' }

        {
            Start-Nitpicking -Script {} -ConfigData @{} -ErrorAction Continue
        } | Should -Throw 'No Nitpick rules were discovered or registered.*'

        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
    }

    It 'validates selectors after acquiring an explicitly requested module without registration' {
        $RuleDiscovery.UseRealDiscovery = $true
        $Module = New-Module -Name NitpickSelectionRules -ScriptBlock {
            function Test-ModuleRule {
                param($ScriptBlockAst)
            }
            Export-ModuleMember -Function Test-ModuleRule
        }
        Import-Module -ModuleInfo $Module

        try {
            $Results = @(Start-Nitpicking -Script {} -Module NitpickSelectionRules `
                -IncludeRule NitpickSelectionRules/ModuleRule -Output Object -ErrorAction Stop)

            $Results | Should -HaveCount 1
            $Results[0].RuleCount | Should -Be 1
            $Results[0].FindingCount | Should -Be 0
            @(Get-Nitpick) | Should -HaveCount 0
        } finally {
            Remove-Module NitpickSelectionRules -Force
        }
    }

    It 'does not persist automatically discovered rules even after repeated invocations' {
        $RuleDiscovery.UseRealDiscovery = $true
        foreach ($Invocation in 1..2) {
            $Results = @(Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot -Output Object)
            $Results[0].RuleCount | Should -Be 1
            @(Get-Nitpick) | Should -HaveCount 0
        }
    }

    It 'preserves explicit metadata and executes the same discovered callable only once' {
        $RuleDiscovery.UseRealDiscovery = $true
        $Registered = Register-Nitpick -Callable (Get-Command Test-TypeTestWithUnaryNot -Module Nitpick) `
            -Category Quality -Source CustomSource -PassThru
        $Results = @(Start-Nitpicking -Script '-not ($Value -is [int])' `
            -IncludeRule Nitpick/TypeTestWithUnaryNot -Output Object -ErrorAction Stop)

        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Summary.RuleCount | Should -Be 1
        $Summary.FindingCount | Should -Be 1

        $Remaining = @(Get-Nitpick)
        $Remaining | Should -HaveCount 1
        [object]::ReferenceEquals($Remaining[0], $Registered) | Should -BeTrue
        $Remaining[0].Category | Should -Be Quality
        $Remaining[0].Source | Should -Be CustomSource
    }

    It 'uses explicit editor enablement rather than discovered defaults' {
        $RuleDiscovery.UseRealDiscovery = $true
        Register-Nitpick -Callable (Get-Command Test-TypeTestWithUnaryNot -Module Nitpick) -EditorEnabled $false
        {
            Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot -EditorMode
        } | Should -Throw '*No eligible Nitpick rules remain*'
        (Get-Nitpick -Name TypeTestWithUnaryNot).EditorEnabled | Should -BeFalse
    }

    It 'rejects a conflicting explicit callable without modifying the registry or reading targets' {
        $RuleDiscovery.UseRealDiscovery = $true
        $Registered = Register-Nitpick `
            -Callable { param ($ScriptBlockAst) } `
            -Namespace Nitpick -Name TypeTestWithUnaryNot -Source Tests -PassThru

        Mock New-AstDocument -ModuleName Nitpick { throw 'Analysis must not start.' }
        {
            Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot -ErrorAction Continue
        } | Should -Throw "*Different Nitpick callables share the rule ID 'Nitpick/TypeTestWithUnaryNot'*"
        Should -Invoke New-AstDocument -ModuleName Nitpick -Times 0 -Exactly -Scope It
        [object]::ReferenceEquals((Get-Nitpick -Name Nitpick/TypeTestWithUnaryNot), $Registered) | Should -BeTrue
    }

    It 'does not partially register discovered rules after selector failure' {
        $RuleDiscovery.UseRealDiscovery = $true
        {
            Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot,MissingRule
        } | Should -Throw '*No Nitpick rules match*'
        @(Get-Nitpick) | Should -HaveCount 0
    }

    It 'unregisters explicit metadata without disabling discovery' {
        $RuleDiscovery.UseRealDiscovery = $true
        Register-Nitpick -Callable (Get-Command Test-TypeTestWithUnaryNot -Module Nitpick) -EditorEnabled $false
        Unregister-Nitpick -Id Nitpick/TypeTestWithUnaryNot
        $Results = @(Start-Nitpicking -Script {} -IncludeRule Nitpick/TypeTestWithUnaryNot -EditorMode -Output Object)
        $Results[0].RuleCount | Should -Be 1
        @(Get-Nitpick) | Should -HaveCount 0
    }

    It 'reports parser errors for in-memory scripts as error findings' {
        $Results = @(
            Start-Nitpicking `
                -Script 'if (' `
                -Output Object `
                -WarningAction SilentlyContinue `
                -ErrorAction SilentlyContinue
        )
        $ParseFinding = $Results | Where-Object RuleId -eq 'Nitpick/PowerShellParseError'
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $ParseFinding | Should -Not -BeNullOrEmpty
        $ParseFinding.Severity | Should -Be 'Error'
        $ParseFinding.Message | Should -Not -BeNullOrEmpty
        $Summary.ErrorCount | Should -BeGreaterThan 0
    }

    It 'reports parser errors for file-backed scripts as error findings' {
        $Path = Join-Path $TestDrive 'ParseError.ps1'
        [System.IO.File]::WriteAllText($Path, 'if (')

        try {
            $Results = @(
                Start-Nitpicking `
                    -Path $Path `
                    -Output Object `
                    -WarningAction SilentlyContinue `
                    -ErrorAction SilentlyContinue
            )
            $ParseFinding = $Results | Where-Object RuleId -eq 'Nitpick/PowerShellParseError'
            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

            $ParseFinding | Should -Not -BeNullOrEmpty
            $ParseFinding.Severity | Should -Be 'Error'
            $ParseFinding.Location | Should -Match 'ParseError\.ps1:'
            $Summary.ErrorCount | Should -BeGreaterThan 0
        } finally {
            Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'continues linting remaining files when a target cannot be read' {
        $MissingPath = Join-Path $TestDrive 'Missing.ps1'
        $ValidPath = Join-Path $TestDrive 'Valid.ps1'
        [System.IO.File]::WriteAllText($ValidPath, '$Value = 1')
        $MissingTarget = [pscustomobject]@{ FullName = $MissingPath }
        $ValidTarget = Get-Item -LiteralPath $ValidPath
        Mock Get-ChildItem -ModuleName Nitpick {
            @($MissingTarget, $ValidTarget)
        }
        $Errors = @()

        try {
            $Results = @(
                Start-Nitpicking `
                    -Path $TestDrive `
                    -Output Object `
                    -WarningAction SilentlyContinue `
                    -ErrorAction SilentlyContinue `
                    -ErrorVariable Errors
            )
            $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

            $Summary.TargetCount | Should -Be 2
            $Summary.FailedTargetCount | Should -Be 1
            $Errors | Should -Not -BeNullOrEmpty
        } finally {
            Remove-Item -LiteralPath $ValidPath -Force -ErrorAction SilentlyContinue
        }
    }

    It 'filters paths using wildcard include and exclude patterns' {
        $IncludedPath = Join-Path $TestDrive 'included.ps1'
        $ExcludedPath = Join-Path $TestDrive 'excluded.ps1'
        $RuleViolation = 'param([Parameter(Mandatory=$true)] [string] $Name)'
        Set-Content -Path $IncludedPath -Value $RuleViolation
        Set-Content -Path $ExcludedPath -Value "$RuleViolation`n$RuleViolation"

        $Results = @(
            Start-Nitpicking `
                -Path $TestDrive `
                -IncludePath '*.ps1' `
                -ExcludePath '*excluded.ps1' `
                -IncludeRule Nitpick/ParameterAttributeBooleanLiteral `
                -Output Object
        )

        $Findings = @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' })
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Findings.Count | Should -Be 1
        $Summary.TargetCount | Should -Be 1
        $Summary.RuleCount | Should -Be 1
        $Summary.FindingCount | Should -Be 1
        $Summary.InformationCount | Should -Be 1
    }

    It 'applies rule path scopes only to file-backed targets' {
        $RuleScript = {
            [CmdletBinding(DefaultParameterSetName='ScriptBlockAst')]
            param(
                [Parameter(Mandatory,ParameterSetName='ScriptBlockAst')]
                [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst,

                [Parameter(Mandatory,ParameterSetName='Details')]
                [switch] $Details
            )

            if ($Details) {
                return [pscustomobject]@{
                    Name = 'ScopedRule'
                    Source = 'Tests'
                    IncludePath = @('*.dsl.ps1')
                    ExcludePath = @('*/excluded/*')
                }
            }

            New-NitpickFinding `
                -RuleId 'Local/ScopedRule' `
                -Message 'Scoped rule ran' `
                -ViolationExtent $ScriptBlockAst.Extent `
                -Severity Information `
                -ScriptPath $ScriptBlockAst.Extent.File `
                -Explanation 'Verifies scoped dispatch.'
        }

        $ExcludedDirectory = New-Item -Path (Join-Path $TestDrive 'excluded') -ItemType Directory
        Set-Content -Path (Join-Path $TestDrive 'included.dsl.ps1') -Value '$Included'
        Set-Content -Path (Join-Path $TestDrive 'ordinary.ps1') -Value '$Ordinary'
        Set-Content -Path (Join-Path $ExcludedDirectory 'excluded.dsl.ps1') -Value '$Excluded'
        Register-Nitpick `
            -Callable $RuleScript `
            -Name ScopedRule `
            -Source Tests

        $PathResults = @(
            Start-Nitpicking `
                -Path $TestDrive `
                -IncludeRule Local/ScopedRule `
                -Output Object `
                -NoSummary
        )

        $LiteralFile = Join-Path $TestDrive 'literal[1].dsl.ps1'
        Set-Content -LiteralPath $LiteralFile -Value '$Literal'

        $LiteralPathParams = @{
            IncludeRule = 'Local/ScopedRule'
            Output = 'Object'
            NoSummary = $true
        }
        $LiteralResults = @(
            Start-Nitpicking -LiteralPath $LiteralFile @LiteralPathParams
        )
        $LiteralExcludedResults = @(
            Start-Nitpicking -LiteralPath $ExcludedDirectory.FullName @LiteralPathParams
        )
        $LiteralOrdinaryResults = @(
            Start-Nitpicking -LiteralPath (Join-Path $TestDrive 'ordinary.ps1') @LiteralPathParams
        )

        $ScriptResults = @(
            Start-Nitpicking `
                -Script { $Anonymous } `
                -IncludeRule Local/ScopedRule `
                -Output Object `
                -NoSummary
        )

        $PathResults.Count | Should -Be 1
        $PathResults[0].Location | Should -Match 'included\.dsl\.ps1:'

        $LiteralResults.Count | Should -Be 1
        $LiteralResults[0].Location | Should -Match 'literal\[1\]\.dsl\.ps1:'
        $LiteralExcludedResults.Count | Should -Be 0
        $LiteralOrdinaryResults.Count | Should -Be 0

        $ScriptResults.Count | Should -Be 1
        $ScriptResults[0].RuleId | Should -Be 'Local/ScopedRule'
    }

    It 'returns only findings when NoSummary is specified' {
        $Results = @(
            Start-Nitpicking `
                -Script { param([Parameter(Mandatory=$true)] [string] $Name) } `
                -IncludeRule Nitpick/ParameterAttributeBooleanLiteral `
                -Output Object `
                -NoSummary
        )

        $Results.Count | Should -Be 1
        $Results[0].GetType().Name | Should -Be 'NitpickFinding'
    }

    It 'does not invoke editor-disabled rules in editor mode' {
        $Rule = {
            param([System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst)

            throw 'Editor-disabled rule was invoked.'
        }
        Register-Nitpick `
            -Callable $Rule `
            -Name EditorDisabledRule `
            -Source Tests `
            -EditorEnabled:$false

        {
            Start-Nitpicking `
                -Script {} `
                -IncludeRule Local/EditorDisabledRule `
                -EditorMode `
                -Output Object `
                -ErrorAction Continue
        } | Should -Throw $NoEligibleRuleMessage
    }

    It 'returns finding and summary text by default' {
        $Script = [scriptblock]::Create(
            'param([Parameter(Mandatory=$true)] [string] $Name)'
        )
        $Results = @(
            Start-Nitpicking `
                -Script $Script.Ast `
                -IncludeRule Nitpick/ParameterAttributeBooleanLiteral 6>&1
        )

        $Results.Count | Should -Be 2
        $Results[0] | Should -BeOfType ([string])
        $Results[0] | Should -Match '^<ScriptBlock>\r?\n  \d+:\d+  information  Nitpick/ParameterAttributeBooleanLiteral  Avoid assigning Boolean values to Parameter attribute arguments\r?\n\z'
        $Results[1] | Should -BeOfType ([string])
        $Results[1] | Should -Match '^1 finding \(1 information\) across 1 target in [\d,]+ ms$'
    }

    It 'returns only summary text without leading spacing when no findings exist' {
        $Results = @(Start-Nitpicking -Script {} -IncludeRule Nitpick/ParameterAttributeBooleanLiteral 6>&1)

        $Results | Should -HaveCount 1
        $Results[0] | Should -BeOfType ([string])
        $Results[0] | Should -Match '^0 findings'
    }

    It 'appends spacing to each target string without separate host output' {
        $Directory = New-Item -Path (Join-Path $TestDrive 'SeparatedFindings') -ItemType Directory
        foreach ($Name in 'First.ps1', 'Second.ps1') {
            [System.IO.File]::WriteAllText(
                (Join-Path $Directory $Name),
                'param([Parameter(Mandatory=$true)] [string] $Name)'
            )
        }

        $Results = @(
            Start-Nitpicking `
                -Path $Directory.FullName `
                -IncludeRule Nitpick/ParameterAttributeBooleanLiteral `
                -NoSummary 6>&1
        )

        $Results.Count | Should -Be 2
        foreach ($Result in $Results) {
            $Result | Should -BeOfType ([string])
            $Result | Should -Match '\S\r?\n\z'
        }
    }

    It 'sorts text findings by source position within each target' {
        $Rule = {
            param([System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst)

            $Variables = @($ScriptBlockAst.FindAll({
                param($Node)
                $Node -is [System.Management.Automation.Language.VariableExpressionAst]
            }, $false))
            foreach ($Variable in $Variables | Sort-Object { $_.Extent.StartLineNumber } -Descending) {
                New-NitpickFinding `
                    -RuleId 'Local/OutOfOrder' `
                    -Message "$($Variable.VariablePath.UserPath) finding" `
                    -ViolationExtent $Variable.Extent `
                    -Severity Information `
                    -ScriptPath '<ScriptBlock>' `
                    -Explanation 'Returns findings out of order.'
            }
        }
        Register-Nitpick -Callable $Rule -Name OutOfOrder -Source Tests
        $Script = [scriptblock]::Create("`$First`n`$Second")

        $RenderedOutput = Start-Nitpicking `
            -Script $Script.Ast `
            -IncludeRule Local/OutOfOrder `
            -NoSummary

        $Lines = $RenderedOutput -split '\r?\n'
        $Lines.Count | Should -Be 4
        $Lines[1] | Should -Match '^  1:1\s+information\s+Local/OutOfOrder\s+First finding$'
        $Lines[2] | Should -Match '^  2:1\s+information\s+Local/OutOfOrder\s+Second finding$'
        $Lines[3] | Should -BeExactly ''
    }

    It 'previews corrections and summarizes detected findings for in-memory input' {
        $Source = 'param([Parameter(Mandatory=$true)] [string] $Name)'
        [array] $Results = Start-Nitpicking `
            -Script $Source `
            -IncludeRule Nitpick/ParameterAttributeBooleanLiteral `
            -FixMode Preview `
            -Output Object

        $Preview = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Preview | Should -Not -BeNullOrEmpty
        $Preview.Report.EffectiveText | Should -Be 'param([Parameter(Mandatory)] [string] $Name)'
        $Preview.Proposal.Diff | Should -Match 'Mandatory=\$true'
        $Preview.Proposal.Diff | Should -Match 'Mandatory'
        $Preview.Proposal.AcceptedCorrections | Should -HaveCount 1
        $Preview.Application.AppliedCorrections | Should -HaveCount 0

        $Summary.FindingCount | Should -Be 1
        $Summary.InformationCount | Should -Be 1
        $Summary.CorrectableFindingCount | Should -Be 1
        $Summary.UnresolvedFindingCount | Should -Be 0
    }

    It 'reports rejected corrections and conflicts in object and text output' {
        $Rule = {
            param([System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst)

            $Extent = $ScriptBlockAst.EndBlock.Statements[0].Extent
            # Conflicting fixes must come from separate findings; two Safe
            # corrections on one finding are skipped as ambiguous alternatives.
            foreach ($Replacement in '$Value = 456', '$Value = 789') {
                $Correction = New-NitpickCorrection `
                    -ViolationExtent $Extent `
                    -ReplacementText $Replacement `
                    -FilePathOrContext '<ScriptBlock>' `
                    -Description "Replace with $Replacement." `
                    -RuleId 'Local/ConflictingRule'

                New-NitpickFinding `
                    -RuleId 'Local/ConflictingRule' `
                    -Message 'Conflicting correction test.' `
                    -ViolationExtent $Extent `
                    -Severity Information `
                    -Corrections $Correction `
                    -ScriptPath '<ScriptBlock>' `
                    -Explanation 'Verifies conflict reporting through Start-Nitpicking.'
            }
        }
        Register-Nitpick -Callable $Rule -Name ConflictingRule -Source Tests

        [array] $Results =
            Start-Nitpicking `
                -Script '$Value = 123' `
                -IncludeRule Local/ConflictingRule `
                -FixMode Preview `
                -Output Object `
                -NoSummary

        $Preview = $Results | Where-Object {
            $_.PSTypeNames -contains 'NitpickCorrectionResult'
        }

        $Preview.Proposal.SkippedCorrections | Should -HaveCount 2
        $Preview.Proposal.Conflicts | Should -HaveCount 1
        $Preview.Proposal.Diff | Should -BeNullOrEmpty
        $Preview.Report.EffectiveText | Should -Be '$Value = 123'

        [string[]] ($Text =
            Start-Nitpicking `
                -Script '$Value = 123' `
                -IncludeRule Local/ConflictingRule `
                -FixMode Preview `
                -Output Text `
                -NoSummary
        ) -join "`n"
        $Text | Should -Match '(?m)^<ScriptBlock>\r?$'
        $Text | Should -Match '  0 corrections applied, 0 corrections accepted, 2 findings skipped, 1 conflict \(proposal: Rejected; application: NotAttempted\)\.'
    }

    It 'errors for <FindingSeverity> findings at the <ErrorOn> threshold: <ShouldError>' -ForEach $SeverityThresholdCases {
        $RuleName = "Threshold$FindingSeverity"
        $RuleSeverity = $FindingSeverity
        $Rule = {
            param([System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst)

            New-NitpickFinding `
                -RuleId "Local/$RuleName" `
                -Message 'Threshold test finding' `
                -ViolationExtent $ScriptBlockAst.Extent `
                -Severity $RuleSeverity `
                -ScriptPath '<ScriptBlock>' `
                -Explanation 'Threshold test finding'
        }.GetNewClosure()

        Register-Nitpick -Callable $Rule -Name $RuleName -Source Tests

        $Results = @(Start-Nitpicking `
            -Script {} `
            -IncludeRule "Local/$RuleName" `
            -ErrorOn $ErrorOn `
            -Output Object `
            -NoSummary `
            -ErrorAction Continue 2>&1)

        @($Results | Where-Object RuleId -eq "Local/$RuleName") | Should -HaveCount 1
        $ThresholdErrors = @($Results | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })

        if ($ShouldError) {
            $ThresholdErrors | Should -HaveCount 1
            $ThresholdErrors[0].Exception.Message |
                Should -BeExactly "Encountered 1 findings at or above the '$ErrorOn' severity threshold."
        } else {
            $ThresholdErrors | Should -BeNullOrEmpty
        }
    }
}
