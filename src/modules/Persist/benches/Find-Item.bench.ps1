Import-Module Profiler
Import-Module Persist -Force

# $Trace = Trace-Script -ScriptBlock {
#     Find-Item -Name 'When.ps1' | Out-Null
# }

# $Trace.Top50SelfDuration | Select-Object -First 15
# $Trace.Top50HitCount | Select-Object -First 15

# Run from the workspace root.
Set-Location "$PSScriptRoot/../../../.."
Write-Host "Current location: $PWD`n"

$Path = $null
$FindItemMS = Measure-Command {
    $Path = Find-Item -Name 'When.ps1'
} | Select-Object -ExpandProperty TotalMilliseconds
Write-Host $Path
Write-Host "Find-Item with `-Name`: ${FindItemMS}ms`n"

$Path = $null
$FindItemMS = Measure-Command {
    $Path = Find-Item -Name '*' -Predicate { $_.Name -like 'When.ps1' }
} | Select-Object -ExpandProperty TotalMilliseconds
Write-Host $Path
Write-Host "Find-Item with `-Predicate`: ${FindItemMS}ms`n"

$Path = $null
$FindItemMS = Measure-Command {
    $Path = Find-Item -Name 'When.ps1' -Hidden
} | Select-Object -ExpandProperty TotalMilliseconds
Write-Host $Path
Write-Host "Find-Item with `-Name` and `-Hidden`: ${FindItemMS}ms`n"

$Path = $null
$GetChildItemMS = Measure-Command {
    $Path = Get-ChildItem -Filter 'When.ps1' -Recurse
} | Select-Object -ExpandProperty TotalMilliseconds
Write-Host $Path
Write-Host "Get-ChildItem with `-Filter`: ${GetChildItemMS}ms`n"

$Path = $null
$GetChildItemMS = Measure-Command {
    $Path = Get-ChildItem -Recurse | Where-Object { $_.Name -like 'When.ps1' }
} | Select-Object -ExpandProperty TotalMilliseconds
Write-Host $Path
Write-Host "Get-ChildItem piped to `Where-Object`: ${GetChildItemMS}ms`n"

$Path = $null
$GetChildItemMS = Measure-Command {
    $Path = Get-ChildItem -Filter 'When.ps1' -Recurse -Force
} | Select-Object -ExpandProperty TotalMilliseconds
Write-Host $Path
Write-Host "Get-ChildItem with `-Filter` -and `-Force` (Hidden): ${GetChildItemMS}ms`n"
