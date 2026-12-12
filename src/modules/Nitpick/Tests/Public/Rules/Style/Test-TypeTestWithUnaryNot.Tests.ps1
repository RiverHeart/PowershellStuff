BeforeAll {
    $RulesPath = Join-Path $PSScriptRoot '../../../../Nitpick.psd1'
    Import-Module $RulesPath -Force
}

Describe 'Test-TypeTestWithUnaryNot' {
    It 'has a dispatch signature compatible with coordinated execution' {
        $Rule = New-Nitpick -Callable (
            Get-Command Test-TypeTestWithUnaryNot -Module Nitpick
        )

        $Rule.Id | Should -Be 'Nitpick/TypeTestWithUnaryNot'
    }

    It 'Reports a negated is expression' {
        $Result = @(Test-TypeTestWithUnaryNot -ScriptBlockAst {
            if (-not ($Value -is [string])) {}

            if (-not ($Value -is [string])) {}
        }.Ast)

        $Result.Count | Should -Be 2
        $Result[0].RuleId | Should -Be 'Nitpick/TypeTestWithUnaryNot'
        $Result[0].Severity | Should -Be 'Information'
        $Result[0].Message | Should -BeLike '*-isnot*'
    }

    It 'Does not report an isnot expression' {
        $Result = @(Test-TypeTestWithUnaryNot -ScriptBlockAst {
            $Value -isnot [string]
        }.Ast)

        $Result.Count | Should -Be 0
    }

    It 'Does not report another negated binary expression' {
        $Result = @(Test-TypeTestWithUnaryNot -ScriptBlockAst {
            -not ($Value -eq 'example')
        }.Ast)

        $Result.Count | Should -Be 0
    }
}
