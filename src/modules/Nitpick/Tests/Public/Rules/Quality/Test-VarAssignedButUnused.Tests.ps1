using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    function Invoke-VarAssignedButUnusedRule {
        param(
            [string] $Source,
            [bool] $Recurse = $false,
            [string] $FilePath
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = if ($FilePath) {
            [Parser]::ParseInput($Source, $FilePath, [ref] $Tokens, [ref] $ParseErrors)
        } else {
            [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        }
        $ParseErrors | Should -BeNullOrEmpty
        Test-VarAssignedButUnused -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{ SearchNestedScriptBlocks = $Recurse }
        }
    }
}

Describe 'Test-VarAssignedButUnused' {
    It 'reports a variable assigned but never used' {
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source '$Unused = 1')

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/VarAssignedButUnused'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].ViolationExtent.Text | Should -Be '$Unused'
        $Findings[0].Message | Should -Be "Variable 'Unused' is assigned but never used."
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report a read, including a read in a nested scriptblock' -ForEach @(
        @{ Label = 'same scope'; Source = '$Used = 1; Write-Output $Used' }
        @{ Label = 'right side'; Source = '$Used = $Used' }
        @{ Label = 'compound assignment'; Source = '$Used = 1; $Used += 2' }
        @{ Label = 'increment'; Source = '$Used = 1; $Used++' }
        @{ Label = 'nested scriptblock'; Source = '$Used = 1; & { Write-Output $Used }' }
        @{ Label = 'function body'; Source = '$Used = 1; function Get-Used { $Used }' }
    ) {
        @(Invoke-VarAssignedButUnusedRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'counts a ref output binding as use' {
        $Source = '$Value = 0; [int]::TryParse(''1'', [ref] $Value)'

        @(Invoke-VarAssignedButUnusedRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'ignores assignments to $null' {
        @(Invoke-VarAssignedButUnusedRule -Source '$null = Write-Output ''discarded''') |
            Should -BeNullOrEmpty
    }

    It 'excludes parameters, automatic variables, and externally shared scopes' {
        $Source = @'
param($DeclaredParameter)
$DeclaredParameter = 2
$_ = 1
$PSScriptRoot = 'changed'
$global:Shared = 1
$script:ModuleState = 2
$env:Feature = 'enabled'
'@

        @(Invoke-VarAssignedButUnusedRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'excludes preference assignments case-insensitively in local and private scopes' {
        $Source = '$erroractionpreference = ''Stop''; $local:WarningPreference = ''Stop''; ' +
            '$private:InformationPreference = ''Continue''; $Ordinary = 1'

        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$Ordinary'

        $Coordinated = @(Start-Nitpicking -Script $Source -ConfigData @{} `
            -IncludeRule Nitpick/VarAssignedButUnused -Output Object -NoSummary)

        $Coordinated | Should -HaveCount 1
        $Coordinated[0].ViolationExtent.Text | Should -Be '$Ordinary'
    }

    It 'reports each unused assignment in its own lexical scope' {
        $Source = @'
$Outer = 1
function Test-Outer {
    $Inner = 2
}
'@

        $TopLevel = @(Invoke-VarAssignedButUnusedRule -Source $Source)
        $Recursive = @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true)

        $TopLevel | Should -HaveCount 1
        $TopLevel.ViolationExtent.Text | Should -Be '$Outer'
        $Recursive | Should -HaveCount 2
        $Recursive.ViolationExtent.Text | Should -Be @('$Outer', '$Inner')
    }

    It 'reports repeated unused assignments only at the first assignment' {
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source '$Unused = 1; $Unused = 2')

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.StartOffset | Should -Be 0
    }

    It 'does not let an outer use count for an inner assignment' {
        $Source = 'function Get-Inner { $Inner = 2 }; Write-Output $Inner'

        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$Inner'
    }

    It 'does not report locals captured by a <Label> closure' -ForEach @(
        @{ Label = 'literal'; Source = '$State = 1; { ''value'' }.GetNewClosure()' }
        @{ Label = 'parenthesized'; Source = '$State = 1; ({ ''value'' }).GetNewClosure()' }
        @{ Label = 'quoted method'; Source = '$State = 1; { ''value'' }.''GetNewClosure''()' }
        @{ Label = 'conditional'; Source = '$State = 1; if ($Enabled) { { ''value'' }.GetNewClosure() }' }
    ) {
        @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true) | Should -BeNullOrEmpty
    }

    It 'continues reporting assignments outside the closure creation scope' {
        $Source = '$Outer = 1; & { $Captured = 2; { $Inner = 3 }.GetNewClosure() }'

        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true)

        $Findings.ViolationExtent.Text | Should -Be @('$Outer', '$Inner')
    }

    It 'distinguishes a closure body from a parent scope starting at the same offset' {
        $Source = '{ $Inner = 1 }.GetNewClosure(); $Outer = 2'
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$Inner'
    }

    It 'reports private assignments even when a closure is created' {
        $Source = '$private:Hidden = 1; { ''value'' }.GetNewClosure()'
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$private:Hidden'
    }

    It 'does not treat <Label> as a proven closure creation' -ForEach @(
        @{ Label = 'an uncalled scriptblock'; Source = '$State = 1; { ''value'' }' }
        @{ Label = 'another method'; Source = '$State = 1; { ''value'' }.ToString()' }
        @{ Label = 'an unknown receiver'; Source = '$State = 1; $Object.GetNewClosure()' }
        @{ Label = 'a call with arguments'; Source = '$State = 1; { ''value'' }.GetNewClosure(1)' }
    ) {
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source -Recurse $true)

        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$State'
    }

    It 'preserves captured locals through coordinated analysis' {
        $Source = '$Foo = ''Foo''; $Bar = ''Bar''; $Actions = @{}; ' +
            '$Actions[''Foo''] = { $Foo }.GetNewClosure(); ' +
            '$Actions[''Bar''] = { $Bar }.GetNewClosure(); $Actions'

        @(
            Start-Nitpicking -Script $Source -IncludeRule Nitpick/VarAssignedButUnused -Output Object -NoSummary
        ) | Should -BeNullOrEmpty

        $ImplicitCapture = '$State = 1; { ''value'' }.GetNewClosure()'

        @(
            Start-Nitpicking -Script $ImplicitCapture -IncludeRule Nitpick/VarAssignedButUnused `
                -Output Object -NoSummary
        ) | Should -BeNullOrEmpty
    }

    It 'excludes assignments in <Block> in a test file' -ForEach @(
        @{ Block = 'BeforeAll' }
        @{ Block = 'AfterAll' }
        @{ Block = 'BeforeEach' }
        @{ Block = 'AfterEach' }
        @{ Block = 'Pester\BeforeAll' }
    ) {
        $Source = "$Block { `$Shared = 1; & { `$Nested = 2 } }"
        @(Invoke-VarAssignedButUnusedRule -Source $Source -FilePath 'Example.TESTS.PS1' -Recurse $true) |
            Should -BeNullOrEmpty
    }

    It 'retains lifecycle-block findings in <Label>' -ForEach @(
        @{ Label = 'ordinary script files'; FilePath = 'Example.ps1' }
        @{ Label = 'in-memory scripts'; FilePath = '' }
    ) {
        $Source = 'BeforeAll { $Shared = 1 }; AfterAll { Write-Output $Shared }'
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source -FilePath $FilePath -Recurse $true)
        $Findings | Should -HaveCount 1
        $Findings[0].ViolationExtent.Text | Should -Be '$Shared'
    }

    It 'continues analyzing test bodies, other commands, and top-level assignments' {
        $Source = @'
$Top = 1
BeforeAll -ScriptBlock:{ $Setup = 1 }
It 'example' { $TestValue = 2 }
Other\BeforeAll { $Other = 3 }
'@
        $Findings = @(Invoke-VarAssignedButUnusedRule -Source $Source -FilePath 'Example.Tests.ps1' -Recurse $true)
        $Findings.ViolationExtent.Text | Should -Be @('$Top', '$TestValue', '$Other')
    }

    It 'excludes a lifecycle block when it is itself the analysis target' {
        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput('BeforeAll { $Shared = 1 }', 'Example.Tests.ps1',
            [ref] $Tokens, [ref] $ParseErrors)
        $Scope = $Ast.Find({
            param($Node)
            $Node -is [ScriptBlockExpressionAst]
        }, $true).ScriptBlock

        @(Test-VarAssignedButUnused -ScriptBlockAst $Scope) | Should -BeNullOrEmpty
    }

    It 'suppresses lifecycle assignments through coordinated file analysis' {
        $Path = Join-Path $TestDrive 'Example.Tests.ps1'
        @'
BeforeAll { $Shared = 1 }
Describe 'example' {
    It 'uses the setup value' { $Shared | Should -Be 1 }
}
'@ | Set-Content -LiteralPath $Path -Encoding UTF8

        @(Start-Nitpicking -Path $Path -IncludeRule Nitpick/VarAssignedButUnused `
            -Output Object -NoSummary) | Should -BeNullOrEmpty
    }

    It 'supports metadata, discovery, coordinated identity, and suppression' {
        $Details = Test-VarAssignedButUnused -Details
        $Details.Name | Should -Be 'VarAssignedButUnused'
        $Details.Category | Should -Be 'Quality'
        $Details.Severity | Should -Be 'Warning'
        @(Find-Nitpick -IncludeRule Nitpick/VarAssignedButUnused) |
            Should -HaveCount 1

        # nitpick disable-next-line Nitpick/LineLengthExceeded
        $Source = '$Unused = 1 # nitpick disable-line Nitpick/VarAssignedButUnused -- Reserved for a future step.'
        @(Start-Nitpicking -Script $Source `
            -IncludeRule Nitpick/VarAssignedButUnused `
            -Output Object -NoSummary) | Should -BeNullOrEmpty
    }
}
