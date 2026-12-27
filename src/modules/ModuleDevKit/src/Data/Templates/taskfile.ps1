# Runs Pester tests
test: {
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

# Cleans the build artifact directory
clean: {
    if ([string]::IsNullOrEmpty($TaskFileRoot)) {
        throw 'The $TaskFileRoot variable is not set.'
    }
    if (-not (Test-Path -LiteralPath $TaskFileRoot -PathType Container)) {
        return
    }
    Remove-Item -Path "$TaskFileRoot/artifacts" -Recurse -Force -ErrorAction SilentlyContinue
}

# Builds the module as a nuget package
build: clean {
    Build-MDKModule -ProjectPath $TaskFileRoot
}

# Publishes the module to the PowerShell Gallery
publish: {
    $ModuleName = Split-Path -Path $TaskFileRoot -Leaf
    $Manifest = Import-PowerShellDataFile -LiteralPath "$TaskFileRoot/$ModuleName.psd1" -ErrorAction Stop
    $Version = $Manifest.ModuleVersion
    $Tag = "$ModuleName/v$Version"

    if ([string]::IsNullOrWhiteSpace($env:PSGalleryApiKey)) {
        throw 'The PSGalleryApiKey environment variable is required to publish.'
    }

    git show-ref --verify --quiet "refs/tags/$Tag"
    $LocalTagExists = $LASTEXITCODE -eq 0

    if (-not $LocalTagExists) {
        Write-Host "Local tag '$Tag' does not exist. Creating it..."
        git tag "$Tag"
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to create local tag $Tag."
        }
    }

    git ls-remote --exit-code --tags origin "refs/tags/$Tag" --quiet | Out-Null
    $RemoteExitCode = $LASTEXITCODE

    if ($RemoteExitCode -ne 0) {
        Write-Host "Remote tag '$Tag' does not exist. Pushing it..."
        git push origin "refs/tags/$Tag"
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to push tag $Tag to remote."
        }
    }

    try {
        $ExistingResource = Find-PSResource `
            -Name $ModuleName `
            -Version $Version `
            -Type Module `
            -Repository 'PSGallery' `
            -ErrorAction Stop
    } catch [Microsoft.PowerShell.PSResourceGet.UtilClasses.ResourceNotFoundException] {
        $ExistingResource = $null
    }

    if ($ExistingResource) {
        Write-Host "Resource $ModuleName ($Version) already exists in PSGallery." -ForegroundColor Yellow
    } else {
        Publish-PSResource `
            -NupkgPath "$TaskFileRoot/artifacts/packages/$ModuleName.$Version.nupkg" `
            -Repository 'PSGallery' `
            -ApiKey $env:PSGalleryApiKey `
            -Verbose

        Write-Host "Published $ModuleName ($Version) to PSGallery!" -ForegroundColor Green
    }
}
