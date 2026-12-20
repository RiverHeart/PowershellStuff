using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module "$PSScriptRoot\..\..\..\..\Nitpick.psd1" -Force
}

AfterAll {
    Remove-Module Nitpick -Force -ErrorAction SilentlyContinue
}

Describe 'MultilineStatementSpacing' {
    It 'separates multiline statements and preserves <Name> line endings' -ForEach @(
        @{ Name = 'LF'; NewLine = "`n" }
        @{ Name = 'CRLF'; NewLine = "`r`n" }
        @{ Name = 'CR'; NewLine = "`r" }
    ) {
        $Source = @(
            'param('
            '    [string] $Name'
            ')'
            '$Value = 1'
            'if ($Value) {'
            '    Write-Output $Value'
            '}'
            '# explain the next assignment'
            '$Next = Get-Item `'
            '    .'
            '$Last = 2'
        ) -join $NewLine
        $Expected = @(
            'param('
            '    [string] $Name'
            ')'
            ''
            '$Value = 1'
            ''
            'if ($Value) {'
            '    Write-Output $Value'
            '}'
            ''
            '# explain the next assignment'
            '$Next = Get-Item `'
            '    .'
            ''
            '$Last = 2'
        ) -join $NewLine
        $Document = New-AstDocument -InputObject $Source
        $Rule = New-Nitpick -Callable Test-MultilineStatementSpacing
        $Findings = @($Rule.Invoke($Document))

        $Findings | Should -HaveCount 4
        $Proposal = Resolve-NitpickCorrectionProposal -Document $Document -Finding $Findings -Rule $Rule
        $Proposal.CandidateText | Should -BeExactly $Expected
        $Proposal.CandidateFindings | Should -HaveCount 0
    }

    It 'does not separate single-line statements, existing gaps, or else clauses' {
        $Source = '$A = 1' + "`n" + '$B = 2' + "`n`n" +
            "if (`$A) {`n    `$B = 3`n} else {`n    `$B = 4`n}`n`n" + '$C = 5'
        @(Test-MultilineStatementSpacing -InputObject (New-AstDocument -InputObject $Source)) |
            Should -HaveCount 0
    }

    It 'leaves same-line statements and semicolons unchanged' {
        $Source = "if (`$true) {`n  1`n}; 2"
        @(Test-MultilineStatementSpacing -InputObject (New-AstDocument -InputObject $Source)) |
            Should -HaveCount 0
    }

    It 'reports without an automatic correction for an invalid snapshot' {
        $Source = "if (`$true) {`n  1`n}`n2`nif ("
        $Document = New-AstDocument -InputObject $Source
        $Findings = @(Test-MultilineStatementSpacing -InputObject $Document)

        $Document.Root.ParseErrors.Count | Should -BeGreaterThan 0
        $Findings.Count | Should -BeGreaterThan 0
        foreach ($Finding in $Findings) {
            $Finding.Corrections | Should -BeNullOrEmpty
        }
    }

    It 'does not treat a blank line inside an attached block comment as a statement separator' {
        $Source = "if (`$true) {`n  1`n}`n<# detail`n`nmore detail #>`n2"
        $Document = New-AstDocument -InputObject $Source
        $Rule = New-Nitpick -Callable Test-MultilineStatementSpacing
        $Findings = @($Rule.Invoke($Document))

        $Findings | Should -HaveCount 1
        $Proposal = Resolve-NitpickCorrectionProposal -Document $Document -Finding $Findings -Rule $Rule
        $Proposal.CandidateText | Should -BeExactly (
            "if (`$true) {`n  1`n}`n`n<# detail`n`nmore detail #>`n2"
        )
    }

    It 'honors nested-scope traversal and fragment boundaries' {
        $Source = "& {`nif (`$true) {`n  1`n}`n2`n}"
        $Root = [Parser]::ParseInput($Source, [ref] $null, [ref] $null)
        $Document = New-AstDocument -InputObject $Root
        @(Test-MultilineStatementSpacing -InputObject $Document) | Should -HaveCount 0
        $Rule = New-Nitpick -Callable Test-MultilineStatementSpacing
        @($Rule.Invoke($Document)) | Should -HaveCount 1

        $Nested = $Root.Find({ param($Node) $Node -is [ScriptBlockExpressionAst] }, $true).ScriptBlock
        $Fragment = New-AstDocument -InputObject $Nested
        $Findings = @(Test-MultilineStatementSpacing -InputObject $Fragment)
        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.StartOffset | Should -BeGreaterOrEqual $Nested.Extent.StartOffset
        $Findings[0].ViolationExtent.EndOffset | Should -BeLessOrEqual $Nested.Extent.EndOffset
    }

    It 'exposes Formatting metadata and is discoverable' {
        (Test-MultilineStatementSpacing -Details).Category | Should -Be 'Formatting'
        @(Find-Nitpick -IncludeRule Nitpick/MultilineStatementSpacing) | Should -HaveCount 1
    }

    It 'inserts before an attached suppression comment without changing its target' {
        $Source = "if (`$true) {`n  1`n}`n# nitpick disable-next-line Nitpick/TrailingWhitespace`n" +
            '$Value = 2  '
        $Result = @(Start-Nitpicking -Script $Source -IncludeRule `
            Nitpick/MultilineStatementSpacing,Nitpick/TrailingWhitespace `
            -FixMode Apply -Output Object -ErrorAction Stop) |
            Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }

        $Result.Report.EffectiveText | Should -BeExactly (
            "if (`$true) {`n  1`n}`n`n# nitpick disable-next-line Nitpick/TrailingWhitespace`n" +
            '$Value = 2  '
        )
        $Result.Report.EffectiveFindings | Should -HaveCount 0
    }

    It 'honors disable-next-line for the statement after an attached comment' {
        $Source = "if (`$true) {`n  1`n}`n# nitpick disable-next-line Nitpick/MultilineStatementSpacing`n2"
        $Results = @(Start-Nitpicking -Script $Source -IncludeRule Nitpick/MultilineStatementSpacing `
            -FixMode Apply -Output Object -ErrorAction Stop)
        $Correction = $Results | Where-Object { $_.PSTypeNames -contains 'NitpickCorrectionResult' }

        if ($Correction) {
            $Correction.Report.EffectiveText | Should -BeExactly $Source
            $Correction.Application.AppliedCorrections | Should -HaveCount 0
        }
        @($Results | Where-Object { $_.GetType().Name -eq 'NitpickFinding' }) | Should -HaveCount 0
    }
}
