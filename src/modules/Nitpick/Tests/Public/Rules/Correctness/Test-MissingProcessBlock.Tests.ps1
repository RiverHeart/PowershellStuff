using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    <#
    .SYNOPSIS
        Parses a fixture and invokes the missing-process-block producer.
    #>
    function Invoke-MissingProcessBlockRule {
        param(
            [string] $Source,

            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty

        Test-MissingProcessBlock -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{
                SearchNestedScriptBlocks = $Recurse
            }
        }
    }
}

Describe 'Test-MissingProcessBlock' {
    It 'reports <Label>' -ForEach @(
        @{ Label = 'pipeline input'; Source = 'param([Parameter(ValueFromPipeline)] $Item) $Item'; Name = '$Item' }

        @{
            Label = 'property-name input'
            Source = 'param([Parameter(ValueFromPipelineByPropertyName)] $Item) $Item'
            Name = '$Item'
        }

        @{ Label = 'explicit true'; Source = 'param([Parameter(ValueFromPipeline=$true)] $Item) $Item'; Name = '$Item' }
        @{ Label = 'numeric true'; Source = 'param([Parameter(ValueFromPipeline=1)] $Item) $Item'; Name = '$Item' }

        @{
            Label = 'fully qualified attribute'
            Source = 'param([System.Management.Automation.ParameterAttribute(ValueFromPipeline)] $Item) $Item'
            Name = '$Item'
        }

        @{
            Label = 'an explicit end block'
            Source = 'param([Parameter(ValueFromPipeline)] $Item) end { $Item }'
            Name = '$Item'
        }

        @{
            Label = 'an explicit begin block'
            Source = 'param([Parameter(ValueFromPipeline)] $Item) begin { $Item }'
            Name = '$Item'
        }
    ) {
        $Findings = @(Invoke-MissingProcessBlockRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/MissingProcessBlock'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].ViolationExtent.Text | Should -BeExactly $Name
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report <Label>' -ForEach @(
        @{ Label = 'a process block'; Source = 'param([Parameter(ValueFromPipeline)] $Item) process { $Item }' }

        @{
            Label = 'a disabled pipeline attribute'
            Source = 'param([Parameter(ValueFromPipeline=$false)] $Item) $Item'
        }

        @{
            Label = 'a disabled numeric pipeline attribute'
            Source = 'param([Parameter(ValueFromPipeline=0)] $Item) $Item'
        }

        @{ Label = 'a parameter without pipeline binding'; Source = 'param([Parameter(Mandatory)] $Item) $Item' }
        @{ Label = 'an unrelated attribute'; Source = 'param([Example(ValueFromPipeline)] $Item) $Item' }

        @{
            Label = 'an unrecognized constant expression'
            Source = 'param([Parameter(ValueFromPipeline=!$true)] $Item) $Item'
        }

        @{
            Label = 'an implicit filter process block'
            Source = 'filter X { param([Parameter(ValueFromPipeline)] $Item) $Item }'
        }
    ) {
        @(Invoke-MissingProcessBlockRule -Source $Source -Recurse $true) | Should -HaveCount 0
    }

    It 'reports each affected parameter once across multiple attributes and parameter sets' {
        $Source = @'
param(
    [Parameter(ValueFromPipeline, ParameterSetName='One')]
    [Parameter(ValueFromPipelineByPropertyName, ParameterSetName='Two')]
    $First,
    [Parameter(ValueFromPipeline=$false, ValueFromPipelineByPropertyName)]
    $Second
)
$First; $Second
'@

        $Findings = @(Invoke-MissingProcessBlockRule -Source $Source)

        $Findings | Should -HaveCount 2
        $Findings[0].ViolationExtent.Text | Should -BeExactly '$First'
        $Findings[1].ViolationExtent.Text | Should -BeExactly '$Second'
    }

    It 'analyzes nested functions and signature parameters only when recursion is enabled' {
        $Source = @'
function First { param([Parameter(ValueFromPipeline)] $One) $One }
function Second([Parameter(ValueFromPipeline)] $Two) { $Two }
filter Third { param([Parameter(ValueFromPipeline)] $Three) end { $Three } }
$Callback = { param([Parameter(ValueFromPipeline)] $Four) $Four }
'@

        @(Invoke-MissingProcessBlockRule -Source $Source) | Should -HaveCount 0
        $Findings = @(Invoke-MissingProcessBlockRule -Source $Source -Recurse $true)
        $Findings | Should -HaveCount 4
        @($Findings.ViolationExtent.Text) | Should -Be @('$One', '$Two', '$Three', '$Four')
    }

    It 'analyzes a directly submitted function body without recursion' {
        $Ast = [Parser]::ParseInput(
            'function Example { param([Parameter(ValueFromPipeline)] $Item) $Item }',
            [ref] $null, [ref] $null
        )

        $Function = $Ast.Find({ param($Node) $Node -is [FunctionDefinitionAst] }, $true)

        @(Test-MissingProcessBlock -ScriptBlockAst $Function.Body) | Should -HaveCount 1
    }

    It 'does not use a process block from a different scope' {
        $Source = 'param([Parameter(ValueFromPipeline)] $Item) $Other = { process { $_ } }; $Item'

        @(Invoke-MissingProcessBlockRule -Source $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'provides metadata, discovery, and coordinated findings' {
        $Details = Test-MissingProcessBlock -Details
        $Details.Name | Should -Be 'MissingProcessBlock'
        $Details.Category | Should -Be 'Correctness'
        $Details.Severity | Should -Be 'Warning'

        @(Find-Nitpick -IncludeRule Nitpick/MissingProcessBlock) | Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking `
                -Script 'function Example { param([Parameter(ValueFromPipeline)] $Item) $Item }' `
                -IncludeRule Nitpick/MissingProcessBlock `
                -Output Object `
                -NoSummary
        )

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/MissingProcessBlock'
    }

    It 'applies to <Extension> file targets according to its path metadata' -ForEach @(
        @{ Extension = '.ps1'; FindingCount = 1 }
        @{ Extension = '.psm1'; FindingCount = 1 }
        @{ Extension = '.psd1'; FindingCount = 1 }
        @{ Extension = '.PS1'; FindingCount = 1 }
        @{ Extension = '.txt'; FindingCount = 0 }
    ) {
        $Path = Join-Path $TestDrive "Input$Extension"
        Set-Content -LiteralPath $Path -Value 'param([Parameter(ValueFromPipeline)] $Item) $Item'

        $Results = @(
            Start-Nitpicking `
                -Path $Path `
                -Filter '*' `
                -IncludePath '*' `
                -IncludeRule Nitpick/MissingProcessBlock `
                -Output Object `
                -ErrorAction Stop
        )

        $Findings = @($Results | Where-Object { $_.RuleId -eq 'Nitpick/MissingProcessBlock' })
        $Summary = $Results[-1]
        $Summary.TargetCount | Should -Be 1
        $Summary.FindingCount | Should -Be $FindingCount
        $Findings | Should -HaveCount $FindingCount
    }

    It 'supports exact qualified suppression' {
        $Source = 'param([Parameter(ValueFromPipeline)] $Item) # nitpick disable-line Nitpick/MissingProcessBlock'

        @(
            Start-Nitpicking `
                -Script $Source `
                -IncludeRule Nitpick/MissingProcessBlock `
                -Output Object `
                -NoSummary
        ) | Should -HaveCount 0
    }

    It 'offers no automatic correction because execution frequency depends on intent' {
        $Source = 'param([Parameter(ValueFromPipeline)] $Item) $Item'
        $Findings = @(Invoke-MissingProcessBlockRule -Source $Source)
        $Rule = Find-Nitpick -IncludeRule Nitpick/MissingProcessBlock

        $Proposal = Resolve-NitpickCorrectionProposal `
            -Script $Source `
            -Finding $Findings `
            -Rule $Rule

        $Proposal.CandidateText | Should -BeExactly $Source
        $Proposal.AcceptedCorrections | Should -BeNullOrEmpty
    }
}
