# Persist

Persist provides per-user storage contexts and commands for reading, writing,
and removing serialized items.

```powershell
Import-Module .\Persist.psd1

$Storage = New-StorageContext -Name 'Nitpick'
Set-StoredItem -Storage $Storage -Name 'Cache' -Value @{ LastUpdated = Get-Date }
$Cache = Get-StoredItem -Storage $Storage -Name 'Cache'
```

By default, contexts are created beneath
`$env:LOCALAPPDATA\Persist\<Name>`. Use `-Publisher` to change the namespace or
`-RootPath` to select another base directory. Stored items use JSON by default;
`-Format CliXml` is also supported. Use `New-StorageContext -Path <directory>`
to store items directly in an exact filesystem directory instead.

`Remove-StoredItem` supports `-WhatIf` and `-Confirm`.
