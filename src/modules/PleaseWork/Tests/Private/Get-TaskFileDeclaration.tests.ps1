Import-Module "$PSScriptRoot/../../PleaseWork.psd1" -Force

InModuleScope PleaseWork {
    Describe 'Get-TaskFileDeclaration' {
        It 'returns ordered task metadata without executing task bodies' {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
        @'
build: test lint { $global:PleaseWorkDeclarationExecuted = $true }
test: { 'test' }
lint: { 'lint' }
'@ | Set-Content -LiteralPath $TaskFile

            $Declarations = @(Get-TaskFileDeclaration -Path $TaskFile)

            $Declarations.Name | Should -Be @('build', 'test', 'lint')
            $Declarations[0].Dependencies | Should -Be @('test', 'lint')
            Get-Variable -Name PleaseWorkDeclarationExecuted -Scope Global -ErrorAction SilentlyContinue |
                Should -BeNullOrEmpty
        }

        It 'separates task dependencies from changed pathspecs' {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
            @'
build: test changed('./Public', './Private') { 'build' }
test: { 'test' }
'@ | Set-Content -LiteralPath $TaskFile

            $Declaration = @(Get-TaskFileDeclaration -Path $TaskFile)[0]

            $Declaration.Dependencies | Should -Be @('test')
            $Declaration.PathSpecs | Should -Be @('./Public', './Private')
        }

        It 'parses consecutive comments immediately preceding a task as its description' {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
            @'
# Builds the project
# and creates its artifacts.
build: { 'build' }
'@ | Set-Content -LiteralPath $TaskFile

            $Declaration = @(Get-TaskFileDeclaration -Path $TaskFile)[0]

            $Declaration.Description | Should -Be (
                'Builds the project' + [Environment]::NewLine + 'and creates its artifacts.'
            )
        }

        It 'parses an adjacent block comment as a task description' {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
            @'
<# Builds the project. #>
build: { 'build' }
'@ | Set-Content -LiteralPath $TaskFile

            $Declaration = @(Get-TaskFileDeclaration -Path $TaskFile)[0]

            $Declaration.Description | Should -Be 'Builds the project.'
        }

        It 'does not associate a comment separated from a task by an empty line' {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
            @'
# This comment is not the task description.

build: { 'build' }
'@ | Set-Content -LiteralPath $TaskFile

            $Declaration = @(Get-TaskFileDeclaration -Path $TaskFile)[0]

            $Declaration.Comments | Should -BeNullOrEmpty
            $Declaration.Description | Should -BeNullOrEmpty
        }

        It 'captures TaskOptions and removes them from executable task text' {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
            @'
test: {
    [TaskOptions(ApartmentState = 'STA')]
    param([string] $Path)

    "Path=$Path"
}
'@ | Set-Content -LiteralPath $TaskFile

            $Declaration = @(Get-TaskFileDeclaration -Path $TaskFile)[0]

            $Declaration.Options.ApartmentState | Should -Be 'STA'
            $Declaration.ScriptBlockText | Should -Not -Match 'TaskOptions'
            $Declaration.ScriptBlockText | Should -Match 'param\(\[string\] \$Path\)'
            $Declaration.ParameterAsts.Name.VariablePath.UserPath |
                Should -Be 'Path'
        }

        It 'rejects invalid TaskOptions: <Label>' -ForEach @(
            @{
                Label = 'unknown option'
                Source = "test: { [TaskOptions(FutureOption = 'Foo')] param() }"
                Message = "*unknown option 'FutureOption'*"
            }
            @{
                Label = 'unsupported apartment state'
                Source = "test: { [TaskOptions(ApartmentState = 'Invalid')] param() }"
                Message = "*must be 'STA' or 'MTA'*"
            }
            @{
                Label = 'positional option'
                Source = "test: { [TaskOptions('STA')] param() }"
                Message = '*does not accept positional arguments*'
            }
            @{
                Label = 'duplicate attributes'
                Source = @'
test: {
    [TaskOptions(ApartmentState = 'STA')]
    [TaskOptions(ApartmentState = 'MTA')]
    param()
}
'@
                Message = '*only one TaskOptions attribute*'
            }
            @{
                Label = 'parameter placement'
                Source = "test: { param([TaskOptions()] [string] `$Path) }"
                Message = '*must decorate the task body, not a task parameter*'
            }
        ) {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
            $Source | Set-Content -LiteralPath $TaskFile

            { Get-TaskFileDeclaration -Path $TaskFile } |
                Should -Throw $Message
        }

        It 'rejects nonliteral changed pathspecs' {
            $TaskFile = Join-Path $TestDrive 'TaskFile.ps1'
            "build: changed(`$Path) { 'build' }" | Set-Content -LiteralPath $TaskFile

            { Get-TaskFileDeclaration -Path $TaskFile } |
                Should -Throw "Changeset filters for task 'build' must contain only string pathspecs."
        }
    }
}

