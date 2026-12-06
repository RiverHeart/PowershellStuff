@{
    RootModule = 'MDKBootstrap.psm1'
    ModuleVersion = '0.1.0'
    CompatiblePSEditions = @('Desktop', 'Core')
    GUID = '5f311b51-3cb6-4e51-94a1-ef79ccbf49e5'
    Author = 'Riverheart'
    Description = 'Initializes local repository module paths for development.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @('Initialize-LocalDev')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @('Init-LocalDev')
    FileList = @(
        'MDKBootstrap.psd1'
        'MDKBootstrap.psm1'
    )
}
