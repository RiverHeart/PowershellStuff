using namespace System.Management.Automation.Language

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\..\..\Nitpick.psd1') -Force -ErrorAction Stop

    <#
    .SYNOPSIS
        Parses a fixture and invokes the empty-catch producer.
    #>
    function Invoke-EmptyCatchRule {
        param(
            [string] $Source,

            [bool] $Recurse = $false
        )

        $Tokens = $null
        $ParseErrors = $null
        $Ast = [Parser]::ParseInput($Source, [ref] $Tokens, [ref] $ParseErrors)
        $ParseErrors | Should -BeNullOrEmpty

        Test-EmptyCatchBlock -ScriptBlockAst $Ast -Context @{
            RuleBehavior = @{
                SearchNestedScriptBlocks = $Recurse
            }
        }
    }
}

Describe 'Test-EmptyCatchBlock' {
    It 'reports an empty <Label>' -ForEach @(
        @{ Label = 'catch block'; Source = 'try {} catch {}'; Extent = '{}' }
        @{ Label = 'typed catch block'; Source = 'try {} catch [System.IO.IOException] {}'; Extent = '{}' }
        @{ Label = 'comment-only catch block'; Source = "try {} catch {`n# Optional error.`n}"; Extent = "{`n# Optional error.`n}" }
        @{ Label = 'whitespace-only catch block'; Source = "try {} catch {`n}" ; Extent = "{`n}" }
    ) {
        $Findings = @(Invoke-EmptyCatchRule -Source $Source)

        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/EmptyCatchBlock'
        $Findings[0].Severity | Should -Be 'Warning'
        $Findings[0].ViolationExtent.Text | Should -BeExactly $Extent
        $Findings[0].Message | Should -BeLike '*silently discards*'
        $Findings[0].Corrections | Should -BeNullOrEmpty
    }

    It 'does not report catches containing an executable action' {
        $Source = @'
try {} catch { Write-Warning $_ }
try {} catch { throw }
try {} catch { $Failure = $_ }
'@

        @(Invoke-EmptyCatchRule -Source $Source) | Should -BeNullOrEmpty
    }

    It 'reports each empty clause' {
        $Source = @'
try {}
catch [System.ArgumentException] {}
catch [System.IO.IOException] { Write-Verbose $_ }
catch {}
'@

        @(Invoke-EmptyCatchRule -Source $Source) | Should -HaveCount 2
    }

    It 'honors nested-scriptblock traversal' {
        $Source = 'function Invoke-Example { try {} catch {} }'

        @(Invoke-EmptyCatchRule -Source $Source) | Should -HaveCount 0
        @(Invoke-EmptyCatchRule -Source $Source -Recurse $true) | Should -HaveCount 1
    }

    It 'provides metadata, discovery, and coordinated findings' {
        $Details = Test-EmptyCatchBlock -Details
        $Details.Name | Should -Be 'EmptyCatchBlock'
        $Details.Category | Should -Be 'Quality'
        $Details.Severity | Should -Be 'Warning'

        @(Find-Nitpick -IncludeRule Nitpick/EmptyCatchBlock) | Should -HaveCount 1

        $Findings = @(
            Start-Nitpicking `
                -Script 'try {} catch {}' `
                -IncludeRule Nitpick/EmptyCatchBlock `
                -Output Object `
                -NoSummary
        )
        $Findings | Should -HaveCount 1
        $Findings[0].RuleId | Should -Be 'Nitpick/EmptyCatchBlock'
    }

    It 'supports exact qualified suppression' {
        $Source = 'try {} catch {} # nitpick disable-line Nitpick/EmptyCatchBlock'

        @(
            Start-Nitpicking `
                -Script $Source `
                -IncludeRule Nitpick/EmptyCatchBlock `
                -Output Object `
                -NoSummary
        ) | Should -HaveCount 0
    }

    It 'offers no automatic correction because intent determines the action' {
        $Source = 'try {} catch {}'
        $Findings = @(Invoke-EmptyCatchRule -Source $Source)
        $Rule = Find-Nitpick -IncludeRule Nitpick/EmptyCatchBlock
        $Proposal = Resolve-NitpickCorrectionProposal `
            -Script $Source `
            -Finding $Findings `
            -Rule $Rule

        $Proposal.CandidateText | Should -BeExactly $Source
        $Proposal.AcceptedCorrections | Should -BeNullOrEmpty
    }
}
