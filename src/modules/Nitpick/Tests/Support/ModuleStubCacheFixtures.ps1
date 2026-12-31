function New-TestModuleStubCache {
    param([string] $CacheDirectory)

    $Records = @(
        @{
            Name = 'Get-CacheFixture'
            ModuleName = 'NitpickCacheFixture'
            ModuleVersion = '1.2.3'
            CommandType = 'Cmdlet'
            Aliases = @()
            Parameters = @(
                @{
                    Name = 'Name'
                    TypeName = 'System.String'
                    Aliases = @()
                    ParameterSets = @(@{ ParameterSetName = '__AllParameterSets'; IsMandatory = $true })
                }
            )
        }
    )

    $FileName = 'nitpickcachefixture_1.2.3_{0}_{1}.json' -f $PSVersionTable.PSEdition, $PSVersionTable.PSVersion
    $Path = Join-Path $CacheDirectory $FileName
    [void] [System.IO.Directory]::CreateDirectory($CacheDirectory)
    [System.IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Records -Depth 10))
    return Get-Item -LiteralPath $Path -ErrorAction Stop
}
