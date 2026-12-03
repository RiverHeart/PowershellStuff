## Test configuration

A root `pester.json` marked with `"isRoot": true` defines exactly one layout:

- `Projects` lists project names and their `ConfigPath` values.
- `TestSuites` defines named suites for a single project. Each suite has either
  an inline `Run` configuration or a `ConfigPath`.
- `Run` configures all tests for a single project without requiring a suite name.

A project config referenced by `Projects` may use either `Run` or `TestSuites`.
Calling `Invoke-MDKTest` without selectors runs every configured project and suite.
Use `-Project` and optionally `-TestSuite` to narrow the run.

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

The formatter prints compact summaries, including discovery and setup errors.
Use `-ShowPassed` to include passing tests. It does not change the result or
set an exit code; callers should inspect `$Result.Result` for failures.
