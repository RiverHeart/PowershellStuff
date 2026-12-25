$PleaseConfig = @{
    BaseRef = 'origin/main'
}

# Runs Pester tests
test: {
    [TaskOptions(ApartmentState = 'STA')]
    param(
        [string] $Project,
        [string] $TestSuite,
        [string[]] $Path,

        [ValidateSet('Desktop', 'Core')]
        [string] $Edition
    )

    Invoke-MDKTest @PSBoundParameters
}

# Runs the Nitpick linter against changed files or all when `-All` is given.
lint: {
    param([switch] $All)

    if ($All) {
        Start-Nitpicking
    } else {
        git diff --name-only --diff-filter=d --relative $TaskFileRoot | Start-Nitpicking
    }
}

# Formats the code using Nitpick
format: {
    param([switch] $All)

    if ($All) {
        Start-Nitpicking -Format
    } else {
        git diff --name-only --diff-filter=d --relative $TaskFileRoot | Start-Nitpicking -Format
    }
}

# Installs dev dependencies
install: {
    if ($null -ne $env:VSCODE_INJECTION) {
        Write-Warning "Skipping install in VSCode injection context."
        return
    }

    $Project = Import-PowerShellDataFile -LiteralPath "$TaskFileRoot/project.psd1"
    $Project.DevDependencies.GetEnumerator() | ForEach-Object {
        $InstallParams = @{
            Name = $_.Key
            Scope = 'CurrentUser'
            Verbose = $true
        }
        if ($_.Value.StartsWith('^')) {
            $InstallParams.MinimumVersion = $_.Value.TrimStart('^')
        } else {
            $InstallParams.RequiredVersion = $_.Value
        }
        Install-Module @InstallParams
    }
}

