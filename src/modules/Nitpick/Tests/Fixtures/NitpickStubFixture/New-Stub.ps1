Set-Location $PSScriptRoot

#Import-Module Nitpick -ErrorAction Stop
New-NitpickModuleStub `
    -Name NitpickStubFixture `
    -Path (Join-Path $PSScriptRoot 'stub.example.json')
