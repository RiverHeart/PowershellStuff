Set-Location $PSScriptRoot

Import-Module Nitpick -ErrorAction Stop -Force
New-NitpickModuleStub `
    -Name ./NitpickStubFixture `
    -Path (Join-Path $PSScriptRoot 'stub.example.json') `
    -Force
