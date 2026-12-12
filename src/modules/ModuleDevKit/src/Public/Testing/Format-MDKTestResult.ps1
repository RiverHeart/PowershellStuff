using namespace System.Management.Automation

<#
.SYNOPSIS
    Formats Pester results as a compact, failure-focused summary.

.DESCRIPTION
    Formats the result of Invoke-Pester -PassThru without running tests or
    changing their execution scope. Non-passing tests are grouped by test file
    and prefixed with the test declaration line, when available. Discovery and
    setup failures are reported separately because they are not included in
    Pester's failed test count.

.PARAMETER InputObject
    A Pester result returned by Invoke-Pester -PassThru.

.PARAMETER ShowPassed
    Includes passing tests in the output.

.EXAMPLE
    Run tests quietly and display a compact summary.

    Invoke-Pester -Output None -PassThru | Format-MDKTestResult
#>
function Format-MDKTestResult {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [ValidateNotNull()]
        [Pester.Run] $InputObject,

        [switch] $ShowPassed
    )

    process {
        function Get-FirstTestErrorLine {
            param([object[]] $ErrorRecords)

            foreach ($Record in @($ErrorRecords)) {
                $Exception = $Record.Exception
                if ($Exception -is [ParseException] -and @($Exception.Errors).Count -gt 0) {
                    $ParseError = @($Exception.Errors)[0]
                    return ('{0}:{1}: {2}' -f
                        $ParseError.Extent.File,
                        $ParseError.Extent.StartLineNumber,
                        $ParseError.Message
                    )
                }

                $Message = if ($Exception) { $Exception.Message } else { "$Record" }
                if (-not [string]::IsNullOrWhiteSpace($Message)) {
                    return ($Message -split "`r?`n")[0]
                }
            }

            return ''
        }

        $Passing = @($InputObject.Tests | Where-Object Result -eq 'Passed')
        $NonPassing = @($InputObject.Tests | Where-Object {
            $_.Result -ne 'Passed' -and $_.Result -ne 'NotRun'
        })
        $FailedContainers = @($InputObject.Containers | Where-Object {
            $_.Result -eq 'Failed' -and @($_.ErrorRecord).Count -gt 0
        })
        $FailedBlocks = @($InputObject.FailedBlocks | Where-Object {
            @($_.ErrorRecord).Count -gt 0
        })

        if ($ShowPassed) {
            foreach ($Test in $Passing) {
                Write-Output ("[+] {0}" -f $Test.ExpandedPath)
            }
        }

        foreach ($Container in $FailedContainers) {
            Write-Output ("[-] Container failed: {0}`n    {1}" -f
                $Container.Item,
                (Get-FirstTestErrorLine $Container.ErrorRecord)
            )
        }
        foreach ($Block in $FailedBlocks) {
            Write-Output ("[-] Block failed: {0}`n    {1}" -f
                $Block.ExpandedPath,
                (Get-FirstTestErrorLine $Block.ErrorRecord)
            )
        }

        $TestGroups = $NonPassing | Group-Object {
            $Path = $_.ScriptBlock.Ast.Extent.File
            if ([string]::IsNullOrWhiteSpace($Path)) { '<unknown file>' } else { $Path }
        }

        foreach ($Group in $TestGroups) {
            Write-Output ("{0}" -f $Group.Name)

            foreach ($Test in $Group.Group) {
                $ErrorMessage = Get-FirstTestErrorLine $Test.ErrorRecord

                if ([string]::IsNullOrWhiteSpace($ErrorMessage) -and $Test.Block) {
                    $ErrorMessage = Get-FirstTestErrorLine $Test.Block.ErrorRecord
                }

                $Line = if ($Test.StartLine -gt 0) { $Test.StartLine } else { '?' }

                if ([string]::IsNullOrWhiteSpace($ErrorMessage)) {
                    Write-Output ("  {0}: {1} ({2})" -f $Line, $Test.ExpandedPath, $Test.Result)
                } else {
                    Write-Output ("  {0}: {1} ({2}) - {3}" -f
                        $Line, $Test.ExpandedPath, $Test.Result, $ErrorMessage)
                }
            }
        }
        if ($NonPassing.Count -eq 0 -and $FailedContainers.Count -eq 0 -and
            $FailedBlocks.Count -eq 0 -and -not $ShowPassed
        ) {
            Write-Output 'All tests passed. No non-passing tests to report.'
        }

        Write-Output ("Tests completed in {0:N2}s" -f $InputObject.Duration.TotalSeconds)
        Write-Output (
            "Tests Passed: {0}, Failed: {1}, Skipped: {2}, Inconclusive: {3}, NotRun: {4}" -f
            $InputObject.PassedCount,
            $InputObject.FailedCount,
            $InputObject.SkippedCount,
            $InputObject.InconclusiveCount,
            $InputObject.NotRunCount
        )

        if ($FailedContainers.Count -gt 0 -or $FailedBlocks.Count -gt 0) {
            Write-Output ("Failed Containers: {0}, Failed Blocks: {1}" -f
                $FailedContainers.Count, $FailedBlocks.Count
            )
        }
    }
}
