BeforeAll {
    $ModuleManifest = Join-Path -Path $PSScriptRoot -ChildPath '../ModuleDevKit.psd1'
    Import-Module $ModuleManifest -Force -ErrorAction Stop
}

Describe 'Get-GitRepositoryRoot' {
    It 'finds the repository root from the current directory without arguments' {
        $RepositoryPath = Join-Path $TestDrive 'Repository'
        $NestedPath = Join-Path $RepositoryPath 'Nested'
        $null = New-Item -Path $RepositoryPath -ItemType Directory -Force
        $null = New-Item -Path $NestedPath -ItemType Directory -Force

        $GitExecutable = (Get-Command git -CommandType Application -ErrorAction Stop).Source
        $null = & $GitExecutable -C $RepositoryPath init --quiet 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to initialize the test repository at '$RepositoryPath'."
        }

        Push-Location -LiteralPath $NestedPath
        try {
            Get-GitRepositoryRoot | Should -Be ([System.IO.Path]::GetFullPath($RepositoryPath))
        } finally {
            Pop-Location
        }
    }
}
