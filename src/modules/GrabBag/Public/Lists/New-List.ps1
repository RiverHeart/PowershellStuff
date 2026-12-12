<#
.SYNOPSIS
    Creates a new generic list of the specified type and adds items to it.

.EXAMPLE
    Create a list from a single item.

    function SingleItem { return @(1) }
    $List = SingleItem | New-List -Type int32
    $List.GetType()  # List[Int32]
    $List[0].GetType()  # Int32

.EXAMPLE
    Create a list from multiple items.

    function MultiItem { return @(1, 2, 3) }
    $List = MultiItem | New-List -Type int32
    $List.GetType()  # List[Int32]
    $List[0].GetType()  # Int32

.EXAMPLE
    Create a list from an array of arrays.

    function NestedArray { return @(@(1,2), @(3,4)) }
    $List = NestedArray | New-List -Type List[Int32]
    $List.GetType()  # List[List[Int32]]
    $List[0].GetType()  # List[Int32]
    $List[0]  # @(1,2)
    $List[1]  # @(3,4)
#>
function New-List {
    [CmdletBinding()]
    [OutputType([System.Collections.IList])]
    param(
        [Parameter(Mandatory,ValueFromPipeline)]
        [AllowNull()]
        [object] $InputObject,

        [Parameter(Position=0)]
        [string] $Type = 'object',

        [switch] $Enumerate
    )

    begin {
        $NeedsContainer = $Type.EndsWith('[]')
        if ($NeedsContainer) {
            $Type = $Type.Substring(0, $Type.Length - 2)
        }
        $List = New-Object "System.Collections.Generic.List[$Type]"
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
        if ($NeedsContainer) {
            $Container = New-Object "System.Collections.Generic.List[$Type]"
            foreach ($Item in $List) {
                $Container.Add($Item)
            }
            $List = $Container
        }
        return ,$List
    }
}
