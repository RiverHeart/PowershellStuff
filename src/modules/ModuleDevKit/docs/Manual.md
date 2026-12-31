## Test configuration

A root `pester.json` marked with `"isRoot": true` defines exactly one layout:

- `Projects` lists project names and their `ConfigPath` values.
- `TestSuites` defines named suites for a single project. Each suite has either
  an inline `Run` configuration or a `ConfigPath`.
- `Run` configures all tests for a single project without requiring a suite name.

A project config referenced by `Projects` may use either `Run` or `TestSuites`.
Calling `Invoke-MDKTest` without selectors uses `Name` from the nearest
`project.psd1`, searching upward from the caller's location through the repository
root. All suites for that project run, including when called from a subdirectory
or through `pw test`. A malformed project file or an unconfigured project name
reports an error rather than running every project.

Without a project file, a single configured project runs automatically. When
multiple projects are configured, `-Project` is required, even if `-TestSuite`
is supplied. Project selection accepts wildcard patterns: use `-Project 'Nitpick*'`
to select matching projects or `-Project '*'` to explicitly run everything.
An unmatched pattern reports an error.

Explicit `-Project` or `-TestSuite` selectors override discovery.
`-ListSuites` continues to list all configured targets without requiring selection;
`-ListTags` uses the same project discovery as a test run.

Use `-Edition Desktop` or `-Edition Core` to run in a different PowerShell
edition. The target executable and required modules must be installed. The child
process restores the target user module path before importing ModuleDevKit and
preserves the caller's module paths. Formatted output is forwarded to the caller;
`-PassThru` is not supported across editions. Same-edition calls remain in process.

```powershell
Invoke-MDKTest -Project Nitpick -Edition Desktop
```

`New-MDKTestConfiguration` resolves the same target layouts without invoking
Pester. It returns one object per selected target, with `ProjectName`,
`TestSuiteName`, `ConfigPath`, `RepositoryRoot`, and a `Configuration` property
containing a Pester configuration. Select targets with `-Project` and
`-TestSuite`; use `-Path`, `-Tag`, and `-ExcludeTag` for focused runs.

```powershell
foreach ($Target in @(New-MDKTestConfiguration -Project Nitpick)) {
    $Result = Invoke-Pester -Configuration $Target.Configuration
    $Result | Format-MDKTestResult
}
```

## Formatting Pester results

Run Pester with `-PassThru` and format its result separately to avoid changing
the scope in which Pester runs:

```powershell
$Result = Invoke-Pester -Output None -PassThru
$Result | Format-MDKTestResult
```

The formatter groups non-passing tests by file and prefixes each with its test
declaration line. It reports discovery and setup errors separately; tests without
a file or line use an explicit unknown-location placeholder. Use `-ShowPassed`
to include passing tests. It does not change the result or set an exit code;
callers should inspect `$Result.Result` for failures.

### Finding slow tests

In the current PowerShell edition, `Invoke-MDKTest -PassThru` already returns
the Pester timing data. Rank containers to find slow files (including their
shared setup), then rank tests to find slow cases:

```powershell
Init-LocalDev
$Result = Invoke-MDKTest -Project Nitpick -PassThru

$Result.Containers | Sort-Object Duration -Descending | Select-Object -First 10 `
    @{Name = 'File'; Expression = { $_.Item.FullName }}, Duration, DiscoveryDuration, UserDuration, FrameworkDuration
$Result.Tests | Sort-Object Duration -Descending | Select-Object -First 10 `
    ExpandedPath, Duration, UserDuration, FrameworkDuration
```

Pester's user time includes fixture setup and time spent waiting on I/O or child
processes; it does not identify why those operations took time. To measure
end-to-end time, including runner startup, wrap the same invocation in
`Measure-Command` and compare runs in fresh PowerShell processes.
