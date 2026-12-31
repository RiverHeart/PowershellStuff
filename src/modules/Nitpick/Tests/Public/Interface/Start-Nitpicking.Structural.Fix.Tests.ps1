BeforeAll {
    Import-Module "$PSScriptRoot\..\..\..\Nitpick.psd1" -Force
    . "$PSScriptRoot\..\..\Support\RuleDiscoveryFixture.ps1"
    $PreviousQuietWhatIf = $env:WHATIF__QUIET
    $env:WHATIF__QUIET = $true
}

AfterAll {
    Remove-Module Nitpick -Force -ErrorAction SilentlyContinue
    $env:WHATIF__QUIET = $PreviousQuietWhatIf
}

Describe 'Start-Nitpicking coordinated structural transactions' {
    It 'uses native nested traversal for initial analysis and fix reanalysis' {
        $Source = 'function Test-Value { param([Parameter(Mandatory=$true)] [string] $Name); -not ($Name -is [string]) }'
        $Rules = @('Nitpick/TypeTestWithUnaryNot', 'Nitpick/ParameterAttributeBooleanLiteral')
        $Initial = @(Start-Nitpicking -Script $Source -IncludeRule $Rules -Output Object -NoSummary)
        $Initial | Should -HaveCount 2

        foreach ($Finding in $Initial) {
            $Finding.GetType().Name | Should -Be 'NitpickFinding'
        }

        [array] $Output = Start-Nitpicking `
            -Script $Source `
            -IncludeRule $Rules `
            -FixMode Apply `
            -Output Object `
            -NoSummary

        $Result = $Output | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Result.Proposal.OriginalFindings | Should -HaveCount 2
        $Result.Proposal.AcceptedCorrections | Should -HaveCount 2
        $Result.Proposal.WasReanalyzed | Should -BeTrue
        $Result.Report.EffectiveFindings | Should -HaveCount 0
        $Result.Report.EffectiveText | Should -BeExactly 'function Test-Value { param([Parameter(Mandatory)] [string] $Name);  ($Name -isnot [string]) }'

    }

    It 'annotates previews while preserving navigable reason headers and formatter alignment' {
        $Source = 'param([Parameter(Mandatory=$true)] [string] $Name)'
        $OriginalNoColor = $env:NO_COLOR
        try {
            $env:NO_COLOR = '1'
            $Result = Start-Nitpicking `
                -Script $Source `
                -IncludeRule Nitpick/ParameterAttributeBooleanLiteral `
                -FixMode Preview `
                -Output Object `
                -NoSummary

            $Proposal = $Result.Proposal
            $Edit = $Proposal.AcceptedCorrections[0].TextEdits[0]
            $Edit.ExpectedText | Should -BeExactly '=$true'
            $Edit.ReplacementText | Should -BeExactly ''
            $Proposal.Diff | Should -BeExactly (@(
                ('1:{0}  {1}' -f ($Edit.StartOffset + 1), $Edit.Reason),
                "  1 | - $Source",
                ('    |   ' + (' ' * $Edit.StartOffset) + ('^' * ($Edit.EndOffset - $Edit.StartOffset))),
                '    | + param([Parameter(Mandatory)] [string] $Name)'
            ) -join [Environment]::NewLine)
            $Proposal.AcceptedCorrections | Should -HaveCount 1
            $Proposal.CandidateFindings | Should -HaveCount 0

            $Formatted = InModuleScope Nitpick -Parameters @{ Result = $Result } {
                param ($Result)
                Format-NitpickCorrection -CorrectionResult $Result
            }

            $Expected = @($Proposal.Diff -split '\r?\n' | ForEach-Object { "  $_" })
            $Expected += '', '  1 proposed correction.'
            $Formatted | Should -BeExactly ($Expected -join [Environment]::NewLine)
        } finally {
            $env:NO_COLOR = $OriginalNoColor
        }
    }

    It 'retains nested diagnostic-only findings during fix reanalysis' {
        $Source = 'function Test-Value { -not ($Name -is [string]); -not ($Name -is [string] > $null) }'
        [array] $Output = Start-Nitpicking `
            -Script $Source `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Apply `
            -Output Object `
            -NoSummary

        $Result = $Output | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Result.Proposal.OriginalFindings | Should -HaveCount 2
        $Result.Proposal.WasReanalyzed | Should -BeTrue
        $Result.Report.EffectiveFindings | Should -HaveCount 1
        $Result.Report.EffectiveFindings[0].GetType().Name | Should -Be 'NitpickFinding'
        $Result.Report.EffectiveFindings[0].Corrections | Should -BeNullOrEmpty
        $Result.Report.EffectiveFindings[0].RuleId | Should -Be 'Nitpick/TypeTestWithUnaryNot'
        $Result.Proposal.SkippedCorrections | Should -HaveCount 0
    }

    BeforeEach {
        InModuleScope Nitpick {
            (Get-NitpickRegistry).Nitpicks.Clear()
        }
        $Source = "# $([char]0x00E9)`r`n-not ('literal -is' -is [string]); -not (`$Value -is [int])`r`n"
        $Expected = "# $([char]0x00E9)`r`n ('literal -is' -isnot [string]);  (`$Value -isnot [int])`r`n"
        $Encoding = [System.Text.UTF8Encoding]::new($true, $true)
        $Path = Join-Path $TestDrive 'Structural.ps1'
        [System.IO.File]::WriteAllText($Path, $Source, $Encoding)
        $OriginalBytes = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Path))
    }

    It 'returns in-memory candidate analysis without writing a file-backed Script AST' {
        $Ast = Import-ScriptBlockAst -FilePath $Path
        Mock Save-AstDocument -ModuleName Nitpick { throw 'Memory input must not be saved.' }

        [array] $Results = Start-Nitpicking `
            -Script $Ast `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Apply `
            -Output Object `
            -ErrorOn Information `
            -ErrorAction Stop

        $Result = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Result.Application.Status | Should -Be 'InMemory'
        $Result.Application.WriteResult | Should -BeNullOrEmpty
        $Result.Application.AppliedCorrections | Should -HaveCount 2

        $Result.Proposal.Document.IsFileBacked | Should -BeFalse
        $Result.Proposal.WasReanalyzed | Should -BeTrue
        $Result.Proposal.CandidateText | Should -BeExactly $Expected
        $Result.Proposal.AcceptedCorrections | Should -HaveCount 2
        $Result.Proposal.OriginalFindings | Should -HaveCount 2

        $Result.Report.EffectiveFindings | Should -HaveCount 0
        $Result.Report.EffectiveText | Should -BeExactly $Expected

        $Summary.FindingCount | Should -Be 2
        $Summary.InformationCount | Should -Be 2
        $Summary.CorrectedFindingCount | Should -Be 2
        $Summary.UnresolvedFindingCount | Should -Be 0

        Should -Invoke Save-AstDocument -ModuleName Nitpick -Times 0 -Exactly

        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Path)) | Should -BeExactly $OriginalBytes
    }

    It 'previews and commits equivalent groups with detected counts and preserved bytes' {
        [array] $PreviewOutput = Start-Nitpicking `
            -Path $Path `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Preview `
            -Output Object `
            -ErrorOn Information `
            -ErrorAction Stop

        $Preview = $PreviewOutput | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $PreviewSummary = $PreviewOutput | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Preview.Application.Status | Should -Be 'Preview'
        $Preview.Application.WriteResult | Should -BeNullOrEmpty
        $Preview.Application.AppliedCorrections | Should -HaveCount 0
        $Preview.Report.EffectiveText | Should -BeExactly $Expected
        $Preview.Report.FindingsWithAppliedCorrections | Should -HaveCount 0
        $Preview.Report.FindingsWithAcceptedCorrections | Should -HaveCount 2
        $Preview.Proposal.AcceptedCorrections | Should -HaveCount 2

        $PreviewSummary.FindingCount | Should -Be 2
        $PreviewSummary.InformationCount | Should -Be 2
        $PreviewSummary.CorrectedFindingCount | Should -Be 0
        $PreviewSummary.CorrectableFindingCount | Should -Be 2
        $PreviewSummary.UnresolvedFindingCount | Should -Be 0

        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Path)) | Should -BeExactly $OriginalBytes

        [array] $ApplyOutput = Start-Nitpicking `
            -Path $Path `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Apply `
            -Output Object `
            -ErrorOn Information `
            -Confirm:$false `
            -ErrorAction Stop

        $Applied = $ApplyOutput | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Summary = $ApplyOutput | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Applied.Application.Status | Should -Be 'Written'
        $Applied.Application.WriteResult.WasWritten | Should -BeTrue

        $Applied.Proposal.WasReanalyzed | Should -BeTrue
        $Applied.Proposal.OriginalFingerprint | Should -BeExactly $Preview.Proposal.OriginalFingerprint
        $Applied.Proposal.Diff | Should -BeExactly $Preview.Proposal.Diff
        $Applied.Proposal.CandidateText | Should -BeExactly $Preview.Proposal.CandidateText
        $Applied.Proposal.AcceptedCorrections | Should -HaveCount 2

        $Applied.Report.EffectiveText | Should -BeExactly $Expected

        for ($Index = 0; $Index -lt 2; $Index++) {
            $AppliedCorrection = $Applied.Proposal.AcceptedCorrections[$Index]
            $PreviewCorrection = $Preview.Proposal.AcceptedCorrections[$Index]
            foreach ($Property in @('RuleId', 'Description')) {
                $AppliedCorrection.$Property | Should -BeExactly $PreviewCorrection.$Property
            }
            $AppliedCorrection.TextEdits | Should -HaveCount $PreviewCorrection.TextEdits.Count
            for ($EditIndex = 0; $EditIndex -lt $AppliedCorrection.TextEdits.Count; $EditIndex++) {
                foreach ($Property in @('StartOffset', 'EndOffset', 'ExpectedText', 'ReplacementText')) {
                    $AppliedCorrection.TextEdits[$EditIndex].$Property |
                        Should -BeExactly $PreviewCorrection.TextEdits[$EditIndex].$Property
                }
            }
        }

        $Applied.Application.AppliedCorrections | Should -HaveCount 2
        $Applied.Report.FindingsWithAppliedCorrections | Should -HaveCount 2
        $Applied.Report.EffectiveFindings | Should -HaveCount 0
        $Summary.TargetCount | Should -Be 1
        $Summary.FindingCount | Should -Be 2
        $Summary.InformationCount | Should -Be 2
        $Summary.WarningCount | Should -Be 0
        $Summary.ErrorCount | Should -Be 0
        $Summary.CorrectedFindingCount | Should -Be 2
        $Summary.CorrectableFindingCount | Should -Be 0
        $Summary.UnresolvedFindingCount | Should -Be 0
        $Summary.SkippedFindingCount | Should -Be 0
        $Summary.FailedTargetCount | Should -Be 0
        $ExpectedBytes = [byte[]](@($Encoding.GetPreamble()) + @($Encoding.GetBytes($Expected)))

        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Path)) |
            Should -BeExactly ([Convert]::ToBase64String($ExpectedBytes))

        [array] $SecondOutput = Start-Nitpicking `
            -Path $Path `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Apply `
            -Output Object `
            -ErrorOn Information `
            -Confirm:$false `
            -ErrorAction Stop

        $Second = $SecondOutput | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Second.Proposal.Status | Should -Be 'NoChanges'
        $Second.Proposal.AcceptedCorrections | Should -HaveCount 0
        $Second.Application.Status | Should -Be 'NotAttempted'
        $Second.Application.AppliedCorrections | Should -HaveCount 0
        $Second.Report.EffectiveFindings | Should -HaveCount 0
    }

    It 'uses candidate findings under WhatIf without reporting either group applied' {
        Mock Save-AstDocument -ModuleName Nitpick { throw 'WhatIf must not call Save.' }

        [array] $Results = Start-Nitpicking `
            -Path $Path `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Apply `
            -WhatIf `
            -Output Object `
            -ErrorOn Information `
            -ErrorAction Stop

        $Result = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Result.Application.Status | Should -Be 'WhatIf'
        $Result.Application.WriteResult | Should -BeNullOrEmpty
        $Result.Application.AppliedCorrections | Should -HaveCount 0

        $Result.Proposal.WasReanalyzed | Should -BeTrue
        $Result.Proposal.AcceptedCorrections | Should -HaveCount 2

        $Result.Report.EffectiveText | Should -BeExactly $Expected
        $Result.Report.FindingsWithAppliedCorrections | Should -HaveCount 0
        $Result.Report.FindingsWithAcceptedCorrections | Should -HaveCount 2
        $Result.Report.EffectiveFindings | Should -HaveCount 0

        $Summary.FindingCount | Should -Be 2
        $Summary.CorrectedFindingCount | Should -Be 0
        $Summary.CorrectableFindingCount | Should -Be 2
        $Summary.UnresolvedFindingCount | Should -Be 0

        Should -Invoke Save-AstDocument -ModuleName Nitpick -Times 0 -Exactly

        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Path)) | Should -BeExactly $OriginalBytes
    }

    It 'restores original findings and thresholds when the real transaction fails to commit' {
        Mock Invoke-AstFileReplacement -ModuleName AstEditor {
            throw [System.IO.IOException]::new('Simulated structural commit failure.')
        }

        $Errors = @()

        [array] $Results = Start-Nitpicking `
            -Path $Path `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Apply `
            -Output Object `
            -ErrorOn Information `
            -Confirm:$false `
            -ErrorAction SilentlyContinue `
            -ErrorVariable Errors

        $Result = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }
        $Findings = @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' })

        $Result.Application.Status | Should -Be 'FailedWrite'
        $Result.Application.WriteResult.WasWritten | Should -BeFalse
        $Result.Application.ErrorRecord | Should -Not -BeNullOrEmpty
        $Result.Application.AppliedCorrections | Should -HaveCount 0

        $Result.Proposal.WasReanalyzed | Should -BeTrue
        $Result.Proposal.CandidateText | Should -BeExactly $Expected
        $Result.Proposal.CandidateFindings | Should -HaveCount 0
        $Result.Proposal.AcceptedCorrections | Should -HaveCount 2
        $Result.Proposal.SkippedCorrections | Should -HaveCount 0

        $Result.Report.AnalysisSource | Should -Be 'Original'
        $Result.Report.EffectiveText | Should -BeExactly $Source
        $Result.Report.EffectiveFindings | Should -HaveCount 2
        $Result.Report.FindingsWithAppliedCorrections | Should -HaveCount 0
        $Result.Report.FindingsWithAcceptedCorrections | Should -HaveCount 2

        $Findings | Should -HaveCount 2

        $Summary.FindingCount | Should -Be 2
        $Summary.InformationCount | Should -Be 2
        $Summary.CorrectedFindingCount | Should -Be 0
        $Summary.CorrectableFindingCount | Should -Be 2
        $Summary.UnresolvedFindingCount | Should -Be 2
        $Summary.SkippedFindingCount | Should -Be 0
        $Summary.FailedTargetCount | Should -Be 1

        ($Errors | Out-String) | Should -Match 'Simulated structural commit failure'
        ($Errors | Out-String) | Should -Match "Encountered 2 findings at or above the 'Information' severity threshold"

        Should -Invoke Invoke-AstFileReplacement -ModuleName AstEditor -Times 1 -Exactly

        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Path)) | Should -BeExactly $OriginalBytes

        @(Get-ChildItem $TestDrive -Filter '*.tmp' -Force) | Should -HaveCount 0
    }

    It 'counts diagnostic-only findings remaining after a successful coordinated fix' {
        $MixedSource = '-not ($Value -is [int]); -not ($Other -is [string] > $OutputPath)'
        $MixedExpected = ' ($Value -isnot [int]); -not ($Other -is [string] > $OutputPath)'
        [System.IO.File]::WriteAllText($Path, $MixedSource)
        $Errors = @()

        [array] $Results = Start-Nitpicking `
            -Path $Path `
            -IncludeRule Nitpick/TypeTestWithUnaryNot `
            -FixMode Apply `
            -Output Object `
            -ErrorOn Information `
            -Confirm:$false `
            -ErrorAction SilentlyContinue `
            -ErrorVariable Errors

        $Result = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }
        $Summary = $Results | Where-Object { $_.GetType().Name -eq 'NitpickSummary' }

        $Result.Application.WriteResult.WasWritten | Should -BeTrue
        $Result.Application.AppliedCorrections | Should -HaveCount 1
        $Result.Report.FindingsWithAppliedCorrections | Should -HaveCount 1
        $Result.Report.EffectiveFindings | Should -HaveCount 1
        $Result.Report.EffectiveFindings[0].Corrections | Should -BeNullOrEmpty
        $Result.Report.EffectiveText | Should -BeExactly $MixedExpected

        $Summary.FindingCount | Should -Be 2
        $Summary.InformationCount | Should -Be 2
        $Summary.CorrectedFindingCount | Should -Be 1
        $Summary.UnresolvedFindingCount | Should -Be 1
        $Summary.FailedTargetCount | Should -Be 0

        ($Errors | Out-String) | Should -Match "Encountered 1 findings at or above the 'Information' severity threshold"

        [System.IO.File]::ReadAllText($Path) | Should -BeExactly $MixedExpected
    }
}
