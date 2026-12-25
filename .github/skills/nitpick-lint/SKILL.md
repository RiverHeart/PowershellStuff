---
name: nitpick-lint
description: Use when linting, formatting, or checking PowerShell source in this repository. Prefer Nitpick over PSScriptAnalyzer.
---

# Nitpick Linting and Formatting

Use Nitpick as the default for PowerShell linting and formatting in this
repository, rather than PSScriptAnalyzer. Use PSScriptAnalyzer when the user
explicitly requests it or a task specifically requires its behavior or
integration; do not silently substitute it if Nitpick fails. Nitpick's rule
coverage is different, so a clean result does not establish PSScriptAnalyzer
compliance.

For changes to Nitpick's rules, also load `nitpick-rule-change`. For running
PowerShell tests, load `pwsh-test-runner`; linting does not replace tests.

## Initialize

From the repository root in a fresh PowerShell process, initialize module
discovery before loading repository modules, then import this checkout:

```powershell
Init-LocalDev
Import-Module .\src\modules\Nitpick\Nitpick.psd1 -Force -ErrorAction Stop
```

`Init-LocalDev` is supplied by MDKBootstrap. If it is unavailable, prepend this
checkout's `src\modules` to `PSModulePath` before importing the manifest, so
that its `AstEditor` and `Persist` dependencies can be resolved:

```powershell
$ModulePath = Join-Path $PWD 'src\modules'
$env:PSModulePath = $ModulePath + [IO.Path]::PathSeparator + $env:PSModulePath
Import-Module .\src\modules\Nitpick\Nitpick.psd1 -Force -ErrorAction Stop
```

If initialization or import fails, surface the error rather than reporting a
clean run. Do not install dependencies unless they are actually missing.

## Lint targeted files

Analyze only the changed or requested files first. `-Path` accepts one path at
a time, so pipe an explicit list for multiple targets:

```powershell
$Files = @(
    '.\src\modules\Nitpick\Public\Helpers\New-NitpickFinding.ps1'
    '.\src\modules\Nitpick\Nitpick.psd1'
)
$Files | Start-Nitpicking -Filter '*' -Output Text -ErrorAction Stop
```

Replace the example paths with the actual targets. The default `-Filter` is
`*.ps1`, even for explicitly supplied files; use `-Filter '*'` for an explicit
list containing `.psm1` or `.psd1` files. Do not use that broad filter on a
directory without first ensuring its selected files are all intended targets.
An empty path pipeline produces no output; verify the target list is nonempty
and check the reported target count before claiming a clean run. Omitting both
the path and pipeline analyzes the current directory.

Nitpick reports findings at Information, Warning, and Error severities. Its
default `-ErrorOn Error` does not fail on informational findings or warnings.
For a stricter check use `-ErrorOn Warning` or `-ErrorOn Information` with
`-ErrorAction Stop`; otherwise inspect and report the findings and distinguish
pre-existing issues from those introduced by the task. Use `-Output Object`
when structured findings are needed. Do not expand the task to fix unrelated
existing findings.

Use `Find-Nitpick` to discover rules and `-IncludeRule` or `-Category` to narrow
an intentional focused run. Select native rules by qualified ID, for example
`-IncludeRule Nitpick/MissingProcessBlock`. A focused run is not a full lint.
Nitpick discovers the nearest project configuration from the current directory.
Use `-ConfigFile` or `-ConfigData` to override discovery; `-ConfigData @{}`
disables project configuration for that invocation.

## Preview and apply formatting

Preview before writing and inspect the proposed corrections:

```powershell
$Files | Start-Nitpicking -Filter '*' -Category Formatting -FixMode Preview
```

When formatting is in scope, apply safe formatting corrections only to the
intended files:

```powershell
$Files | Start-Nitpicking -Filter '*' -Format -ErrorAction Stop
```

`-Format` writes file targets and selects only the Formatting category; it
cannot be combined with `-Category`, `-ExcludeCategory`, or `-FixMode`.
`-Format -WhatIf` previews which files would be changed without writing.
Formatting does not cover every finding: for example, line length is
detection-only. Review the diff, rerun lint, and run tests appropriate to any
changed behavior. Do not rewrite unrelated files or suppress findings merely to
make the output clean.

For details on configuration, rule selection, suppression, and correction
semantics, consult `src\modules\Nitpick\Docs\Manual.md`.
