<#
.SYNOPSIS
    Installs the MDKBootstrap script module for local repository development.

.DESCRIPTION
    Creates MDKBootstrap in the current user's module locations for Windows
    PowerShell and PowerShell, allowing Init-LocalDev to be discovered before
    importing repository modules.

.PARAMETER Force
    Replaces the MDKBootstrap manifest and module file when the destination
    module already exists. Other files in the module directory are preserved.

.EXAMPLE
    Install-MDKBootstrap

    Installs MDKBootstrap in the current user's module locations.

.EXAMPLE
    Install-MDKBootstrap -Force

    Replaces the generated MDKBootstrap files in both module locations.
#>
function Install-MDKBootstrap {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([string[]])]
    param(
        [switch] $Force
    )

    $InstallPaths = @(Get-MDKBootstrapInstallPaths)
    $InvalidPaths = @(
        $InstallPaths | Where-Object {
            Test-Path -LiteralPath $_ -PathType Leaf
        }
    )

    if ($InvalidPaths.Count -gt 0) {
        throw "Cannot install MDKBootstrap because a destination is a file: $($InvalidPaths -join ', ')."
    }

    $ExistingPaths = @(
        $InstallPaths | Where-Object {
            Test-Path -LiteralPath $_ -PathType Container
        }
    )
    if ($ExistingPaths.Count -gt 0 -and -not $Force) {
        throw "MDKBootstrap already exists at: $($ExistingPaths -join ', '). Use -Force to replace its manifest and module file."
    }

    $TemplateRoot = Join-Path $Script:ModuleRoot 'src\Data\Templates\MDKBootstrap'
    $TemplateFiles = @(
        'MDKBootstrap.psd1'
        'MDKBootstrap.psm1'
    )

    foreach ($InstallPath in $InstallPaths) {
        if (-not $PSCmdlet.ShouldProcess($InstallPath, 'Install MDKBootstrap')) {
            continue
        }

        $null = New-Item -Path $InstallPath -ItemType Directory -Force -ErrorAction Stop
        foreach ($TemplateFile in $TemplateFiles) {
            Copy-Item `
                -LiteralPath (Join-Path $TemplateRoot $TemplateFile) `
                -Destination $InstallPath `
                -Force:$Force `
                -ErrorAction Stop
        }

        Write-Output -InputObject $InstallPath
    }
}
