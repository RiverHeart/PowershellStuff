using namespace System
using namespace System.IO
using namespace System.Management.Automation

<#
.SYNOPSIS
    Scaffolds a new PowerShell module project with a conventional folder
    structure and starter files.

.DESCRIPTION
    Scaffolds a new PowerShell module project with a conventional folder
    structure and starter files.

.PARAMETER Name
    Name of the project/module.

.PARAMETER Path
    Full destination path for the project directory. The project name is inferred
    from the final path segment.

.PARAMETER Directory
    Parent directory where the project folder should be created when Name is specified.
    Defaults to the current directory.

.PARAMETER Author
    Author of the module.

.PARAMETER Description
    Description of the module.

.PARAMETER ModuleVersion
    Version of the module.

.PARAMETER Bare
    Create a more minimal scaffold with a starter module file and placeholder content,
    without the default folder structure.

.EXAMPLE
    Create a new project called 'MyApp' in the current directory.

    New-MDKProject MyApp

.EXAMPLE
    Create a new project called 'MyApp' in the '/src/modules' directory.

    New-MDKProject /src/modules/MyApp

.EXAMPLE
    Create a new project called 'MyApp' in the 'C:\Projects' directory.

    New-MDKProject -Name MyApp -Directory C:\Projects

.EXAMPLE
    Create a new project called 'MyApp' in the current directory with a minimal scaffold.

    New-MDKProject MyApp -Bare
#>
function New-MDKProject {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium', DefaultParameterSetName='Implicit')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory,ParameterSetName='Implicit',Position=0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [Parameter(Mandatory,ParameterSetName='Explicit')]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(ParameterSetName='Explicit')]
        [ValidateNotNullOrEmpty()]
        [string] $Directory = $PWD,

        [string] $Author,
        [string] $Description = '',
        [version] $ModuleVersion = '0.1.0',

        [switch] $Bare
    )

    if ($PSCmdlet.ParameterSetName -eq 'Implicit') {
        [DirectoryInfo] $FullPath =
            $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

        # NOTE: Validation attributes are still in effect here.
        # Expecting further validation to be handled by file system or downstream logic.
        $Name = $FullPath.Name
        $Directory = $FullPath.Parent.FullName
    }

    $TemplateRoot = [Path]::Combine($script:ModuleRoot, 'src', 'Data', 'Templates')
    $ProjectRoot = Join-Path $Directory $Name
    $SourceRoot = Join-Path $ProjectRoot 'src'

    $ProjectFile = Join-Path $ProjectRoot "project.psd1"
    $ProjectFileTemplate = Join-Path $TemplateRoot "project.psd1"
    $Manifest = Join-Path $ProjectRoot "$Name.psd1"
    $ModuleFileName = "$Name.psm1"
    $ModuleFile = Join-Path $ProjectRoot $ModuleFileName
    $ModuleFileTemplate = Join-Path $TemplateRoot "example.psm1"
    $TaskFile = Join-Path $ProjectRoot 'Taskfile.ps1'
    $TaskFileTemplate = Join-Path $TemplateRoot "taskfile.ps1"
    $PesterConfig = Join-Path $ProjectRoot 'pester.json'
    $PesterConfigTemplate = Join-Path $TemplateRoot "pester.json"

    if (-not $PSCmdlet.ShouldProcess($ProjectRoot, 'Scaffold PowerShell module')) {
        return
    }

    $ProjectRootFull = (New-Directory $ProjectRoot -PassThru).FullName

    $IsEmpty = $ProjectRoot |
        Get-ChildItem -Force |
        Measure-Object |
        Select-Object -ExpandProperty Count

    if ($IsEmpty -gt 0) {
        $PSCmdlet.ThrowTerminatingError(
            [ErrorRecord]::new(
                [InvalidOperationException]::new("Project root '$ProjectRoot' is not empty."),
                'ProjectRootNotEmpty',
                [ErrorCategory]::ResourceExists,
                $ProjectRoot
            )
        )
    }

    $Git = Get-Command git -ErrorAction SilentlyContinue

    # If Git is available, attempt to determine the PublishUri and author information.
    # This section is a bit messy admittedly, I'll likely refactor it later.
    # And yes, these are the lengths I will go to just to avoid copy/pasting a couple strings.
    if ($Git) {
        $Origins = git -C $ProjectRootFull remote get-url origin 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Verbose "Failed to get origin URL."
        }

        if ($Origins.Count -gt 1) {
            # TODO: Prompt the user to select the correct origin.
            Write-Warning "Multiple origin URLs found. User selection not implemented."
        } elseif ($Origins.Count -eq 1) {
            Write-Verbose "Using origin URL: $Origins"
            $Origin = $Origins
        }

        if ($Origin) {
            $Origin = $Origin -replace '\.git$', ''
            $RepoRoot = Get-GitRepositoryRoot -Path $ProjectRootFull

            if ($RepoRoot -eq $ProjectRootFull) {
                $ProjectUri = $Origin
            } else {
                $DefaultBranch = (git `
                    -C $ProjectRootFull `
                    symbolic-ref `
                    --quiet `
                    --short refs/remotes/origin/HEAD 2>$null
                ) -replace 'origin/', ''

                if (-not $DefaultBranch) {
                    $DefaultBranch = 'main'
                }

                # Add plus one to account for the path separator between the
                # repo and project roots.
                $ProjectRootRelative =
                    ($ProjectRootFull.Substring($RepoRoot.Length + 1)) -replace '\\', '/'

                # Right now this assumes Github as the remote host. If different hosts
                # need supported we would have to add switch cases based on the
                # hostname.
                $ProjectUri = "$Origin/tree/$DefaultBranch/$ProjectRootRelative"
            }
        }

        if (-not $Author) {
            $Author = git -C $ProjectRootFull config user.name
            if ($LASTEXITCODE -ne 0) {
                Write-Verbose "Failed to get author name."
            }
        }
    }

    # Personally, I don't think we should assume the user wants their
    # computer username as the author by default.
    if (-not $Author) { $Author = 'Unknown' }

    $ManifestParams = @{
        Path = $Manifest
        ModuleVersion = $ModuleVersion
        Author = $Author
        Copyright = "(c) {{date:yyyy}} $Owners. All rights reserved."
        Description = $Description
        RootModule = $ModuleFileName
        FileList = @("$Name.psd1", $ModuleFileName)
        PowerShellVersion = $PSVersionTable.PSVersion
    }
    if ($Origin) { $ManifestParams.ProjectUri = $ProjectUri }

    New-ModuleManifest @ManifestParams

    Copy-Item $ModuleFileTemplate $ModuleFile
    (Get-Content -Raw -Path $ProjectFileTemplate) -replace '__ModuleName__', $Name |
        Out-File -FilePath $ProjectFile -Force

    if (-not $Bare) {
        "# $Name" | Out-File -FilePath (Join-Path $ProjectRoot 'README.md') -Force
        New-Directory $SourceRoot
        New-Directory (Join-Path $SourceRoot 'Classes')
        New-Directory (Join-Path $SourceRoot 'Public')
        New-Directory (Join-Path $SourceRoot 'Private')
        New-Directory (Join-Path $ProjectRoot 'tests')
        Copy-Item $TaskFileTemplate $TaskFile -Force
        Copy-Item $PesterConfigTemplate $PesterConfig -Force
    }
}
