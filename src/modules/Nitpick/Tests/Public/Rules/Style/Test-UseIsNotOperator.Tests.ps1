BeforeAll {
    $RulesPath = Join-Path $PSScriptRoot '../../../../Nitpick.psd1'
    Import-Module $RulesPath -Force
}

Describe 'Test-UseIsNotOperator' {
    It 'has a dispatch signature compatible with coordinated execution' {
        $Rule = New-Nitpick -Callable (
            Get-Command Test-UseIsNotOperator -Module Nitpick
        )

        $Rule.Id | Should -Be 'Nitpick/UseIsNotOperator'
    }

    It 'Reports a negated is expression' {
        $Result = @(Test-UseIsNotOperator -ScriptBlockAst {
            if (-not ($Value -is [string])) {}

            if (-not ($Value -is [string])) {}
        }.Ast)

        $Result.Count | Should -Be 2
        $Result[0].RuleId | Should -Be 'Nitpick/UseIsNotOperator'
        $Result[0].Severity | Should -Be 'Information'
        $Result[0].Message | Should -BeLike '*-isnot*'
    }

    It 'Does not report an isnot expression' {
        $Result = @(Test-UseIsNotOperator -ScriptBlockAst {
            $Value -isnot [string]
        }.Ast)

        $Result.Count | Should -Be 0
    }

    It 'Does not report another negated binary expression' {
        $Result = @(Test-UseIsNotOperator -ScriptBlockAst {
            -not ($Value -eq 'example')
        }.Ast)

        $Result.Count | Should -Be 0
    }
}
