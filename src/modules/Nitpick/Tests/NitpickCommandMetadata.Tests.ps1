BeforeAll {
    Import-Module -Name "$PSScriptRoot\..\Nitpick.psd1" -Force
}

Describe 'Nitpick command metadata snapshots' {
    It 'preserves command, validation, and per-set binding data in a JSON-friendly snapshot' {
        $Snapshot = & (Get-Module Nitpick) {
            $Binding = [NitpickCommandParameterBinding]::new()
            $Binding.ParameterSetName = 'ByName'
            $Binding.IsMandatory = $true
            $Binding.Position = 0
            $Binding.ValueFromPipeline = $false
            $Binding.ValueFromPipelineByPropertyName = $true

            $Parameter = [NitpickCommandParameterMetadata]::new()
            $Parameter.Name = 'Mode'
            $Parameter.TypeName = 'System.String'
            $Parameter.Aliases = @('M')
            $Parameter.ValidateSet = @('bar', 'baz')
            $Parameter.ValidateSetIgnoreCase = $false
            $Parameter.ParameterSets = @($Binding)

            $Command = [NitpickCommandMetadata]::new()
            $Command.Name = 'Get-Example'
            $Command.CommandType = 'Function'
            $Command.ModuleName = 'Example'
            $Command.ModuleVersion = '1.2.3'
            $Command.File = 'Example.psm1'
            $Command.StartLine = 12
            $Command.DefaultParameterSet = 'ByName'
            $Command.Parameters = @($Parameter)
            Write-Output $Command
        }

        $Data = $Snapshot | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        $Data.Name | Should -Be 'Get-Example'
        $Data.File | Should -Be 'Example.psm1'
        $Data.StartLine | Should -Be 12
        $Data.Parameters | Should -HaveCount 1
        $Data.Parameters[0].Aliases | Should -Be @('M')
        $Data.Parameters[0].ValidateSet | Should -Be @('bar', 'baz')
        $Data.Parameters[0].ValidateSetIgnoreCase | Should -BeFalse
        $Data.Parameters[0].ParameterSets[0].ParameterSetName | Should -Be 'ByName'
        $Data.Parameters[0].ParameterSets[0].IsMandatory | Should -BeTrue
        $Data.Parameters[0].ParameterSets[0].Position | Should -Be 0
        $Data.Parameters[0].ParameterSets[0].ValueFromPipeline | Should -BeFalse
        $Data.Parameters[0].ParameterSets[0].ValueFromPipelineByPropertyName | Should -BeTrue
    }

    It 'distinguishes unknown information from captured empty collections and false flags' {
        $Snapshot = & (Get-Module Nitpick) {
            $Unknown = [NitpickCommandParameterMetadata]::new()
            $Unknown.Name = 'Unknown'
            $Known = [NitpickCommandParameterMetadata]::new()
            $Known.Name = 'Known'
            $Known.Aliases = @()
            $Known.ValidateSet = @()
            $Known.ValidateSetIgnoreCase = $false
            $Binding = [NitpickCommandParameterBinding]::new()
            $Binding.IsMandatory = $false
            $Known.ParameterSets = @($Binding)
            $Command = [NitpickCommandMetadata]::new()
            $Command.Parameters = @($Unknown, $Known)
            Write-Output $Command
        }

        $Data = $Snapshot | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        $Data.StartLine | Should -BeNullOrEmpty
        $Data.Parameters[0].Aliases | Should -Be $null
        $Data.Parameters[0].ValidateSet | Should -Be $null
        $Data.Parameters[0].ParameterSets | Should -Be $null
        $Data.Parameters[1].Aliases | Should -HaveCount 0
        $Data.Parameters[1].ValidateSet | Should -HaveCount 0
        $Data.Parameters[1].ValidateSetIgnoreCase | Should -BeFalse
        $Data.Parameters[1].ParameterSets[0].IsMandatory | Should -BeFalse
        $Data.Parameters[1].ParameterSets[0].Position | Should -Be $null
        $Data.Parameters[1].ParameterSets[0].ValueFromPipeline | Should -Be $null
    }
}
