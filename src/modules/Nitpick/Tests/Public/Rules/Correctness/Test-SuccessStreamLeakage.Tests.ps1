using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    <#
    .SYNOPSIS
        Parses a fixture and invokes the success-stream leakage producer.
    #>
    function Invoke-SuccessStreamLeakageRule {
        param(
            [string] $Source,

            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty

        Test-SuccessStreamLeakage -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{
                SearchNestedScriptBlocks = $Recurse
            }
        }
    }
}

Describe 'Test-SuccessStreamLeakage' {
    It 'reports an unconsumed <Method> result from <Receiver>' -ForEach @(
        @{
            Method = 'Add'
            Receiver = 'typed parameter'
            Source = 'param([System.Collections.ArrayList] $Items) $Items.Add(''value'')'
            Extent = '$Items.Add(''value'')'
        }
        @{
            Method = 'Add'
            Receiver = 'local constructor'
            Source = '$Items = [System.Collections.ArrayList]::new(); $Items.Add(''value'')'
            Extent = '$Items.Add(''value'')'
        }
        @{
            Method = 'Add'
            Receiver = 'direct constructor'
            Source = '[System.Collections.ArrayList]::new().Add(''value'')'
            Extent = '[System.Collections.ArrayList]::new().Add(''value'')'
        }
        @{
            Method = 'Remove'
            Receiver = 'generic list'
            Source = 'param([System.Collections.Generic.List[string]] $Items) $Items.Remove(''value'')'
            Extent = '$Items.Remove(''value'')'
        }
        @{
            Method = 'Append'
            Receiver = 'typed StringBuilder'
            Source = 'param([System.Text.StringBuilder] $Builder) $Builder.Append(''value'')'
            Extent = '$Builder.Append(''value'')'
        }
        @{
            Method = 'AppendLine'
            Receiver = 'local StringBuilder'
            Source = '$Builder = [System.Text.StringBuilder]::new(); $Builder.AppendLine(''value'')'
            Extent = '$Builder.AppendLine(''value'')'
        }
        @{
            Method = 'AppendFormat'
            Receiver = 'direct StringBuilder'
            Source = '[System.Text.StringBuilder]::new().AppendFormat(''{0}'', ''value'')'
            Extent = '[System.Text.StringBuilder]::new().AppendFormat(''{0}'', ''value'')'
        }
        @{
            Method = 'AppendLine'
            Receiver = 'fluent StringBuilder chain'
            Source = 'param([System.Text.StringBuilder] $Builder) $Builder.Append(''value'').AppendLine()'
            Extent = '$Builder.Append(''value'').AppendLine()'
        }
    ) {
        $Findings = @(Invoke-SuccessStreamLeakageRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/SuccessStreamLeakage'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].ViolationExtent.Text | Should -BeExactly $Extent
        $Findings[0].Message | Should -BeLike "*'$Method'*success stream*"
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report consumed or intentionally returned values' {
        $Source = @'
param([System.Collections.ArrayList] $Items)
$null = $Items.Add('one')
[void] $Items.Add('two')
if ($Items.Add('three')) {}
$Items.Add('four') | Out-Null
return $Items.Add('five')
$Items.Add('six') > $null
'@

        @(Invoke-SuccessStreamLeakageRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'does not report unknown types, void mutations, or unrelated methods' {
        $Source = @'
param(
    $Unknown,
    [System.Collections.Generic.List[string]] $List,
    [System.Text.StringBuilder] $Builder
)
$Unknown.Add('value')
$List.Add('value')
$Builder.ToString()
'@

        @(Invoke-SuccessStreamLeakageRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'does not apply StringBuilder method names to unrelated types' {
        $Source = @'
param(
    [System.Collections.Generic.List[string]] $Items,
    [System.Xml.XmlWriter] $Writer
)
$Items.Append('value')
$Writer.AppendLine('value')
'@

        @(Invoke-SuccessStreamLeakageRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'does not report consumed StringBuilder return values' {
        $Source = @'
param([System.Text.StringBuilder] $Builder)
$null = $Builder.Append('one')
[void] $Builder.AppendLine('two')
$Builder.AppendFormat('{0}', 'three') | Out-Null
return $Builder.Append('four')
'@

        @(Invoke-SuccessStreamLeakageRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'does not infer a type through conflicting assignments' {
        $Source = @'
$Items = [System.Collections.ArrayList]::new()
$Items = Get-Items
$Items.Add('value')
'@

        @(Invoke-SuccessStreamLeakageRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'honors nested-scriptblock traversal' {
        $Source = 'function Invoke-Example { param([System.Collections.ArrayList] $Items) $Items.Add(''value'') }'

        @(Invoke-SuccessStreamLeakageRule -Source $Source) | Should -HaveCount 0
        @(Invoke-SuccessStreamLeakageRule -Source $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'provides metadata, discovery, and coordinated findings' {
        $Details = Test-SuccessStreamLeakage -Details
        $Details.Name | Should -Be 'SuccessStreamLeakage'
        $Details.Category | Should -Be 'Correctness'
        $Details.Severity | Should -Be 'Warning'

        @(Find-Nitpick -IncludeRule Nitpick/SuccessStreamLeakage) | Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking `
                -Script 'param([System.Collections.ArrayList] $Items) $Items.Add(''value'')' `
                -IncludeRule Nitpick/SuccessStreamLeakage `
                -Output Object `
                -NoSummary
        )
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/SuccessStreamLeakage'
    }

    It 'supports exact qualified suppression' {
        $Source = 'param([System.Collections.ArrayList] $Items) $Items.Add(''value'') # nitpick disable-line Nitpick/SuccessStreamLeakage'

        @(
            Start-Nitpicking `
                -Script $Source `
                -IncludeRule Nitpick/SuccessStreamLeakage `
                -Output Object `
                -NoSummary
        ) | Should -HaveCount 0
    }
}
