using namespace System.Collections
using namespace System.Collections.Generic

<#
.SYNOPSIS
    Receives an array as input and produces and output variable
    containing the array elements.

.DESCRIPTION
    This function receives an array or single object as input and produces
    an output variable containing the array elements. If the `-Enumerate`
    switch is used, it will iterate over the input array and add each
    element individually to the output list.

.EXAMPLE
    Create an array and add elements to it.

    $Output = [List[int]]::new()
    $Array = 1, 2, 3
    $Array | Add-ListItem -List $Output
    $Output.GetType()  # Object[] instead of List[int]
    $Output[0].GetType()  # System.Int32
    $ListTest  # 1, 2, 3

.EXAMPLE
    Guard an array from being unrolled into a single item when added to a list.

    function Unroll { return @(1) }
    $BadOutput = Unroll
    $BadOutput.GetType()  # Int32

    $GoodOutput = [List[int]]::new()
    Unroll | Add-ListItem -List $GoodOutput
    $GoodOutput.GetType()  # List[Int32]
#>
function Add-ListItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,ValueFromPipeline)]
        [AllowNull()]
        [object] $InputObject,

        # List is pass by reference and will be modified directly
        [Parameter(Mandatory,Position=0)]
        [IList] $List,

        [string] $Variable = 'ListTest',

        [switch] $Enumerate
    )

    begin {
        if ($List.IsFixedSize) {
            throw "The provided list is fixed size and cannot be modified."
        }
    }

    process {
        if ($Enumerate) {
            foreach ($Item in $InputObject) {
                $List.Add($Item)
            }
        } else {
            $List.Add($InputObject)
        }
    }

    end {
        # Check if the caller is in the same SessionState (same module or script)
        $CallerModule = $PSCmdlet.SessionState.PSVariable.GetValue($ExecutionContext).SessionState.Module
        $LocalModule = $ExecutionContext.SessionState.Module

        # Same script (both $null) or same module.
        if ($CallerModule -eq $LocalModule) {
            Set-Variable -Name $Variable -Value $List -Scope 1
        }
        # Different module, set the variable in the caller's session state.
        else {
            $PSCmdlet.SessionState.PSVariable.Set($Variable, $List)
        }
    }
}
