---
name: pwsh-profiler
description: Use when profiling PowerShell scripts or commands to identify performance bottlenecks with the Profiler module.
---

# PowerShell Profiler

Use the PowerShell `Profiler` module to locate expensive lines and frequently
executed code. A trace runs the target command: check for side effects before
profiling, and use a representative, safe workload. Tracing adds overhead, so
use separate untraced benchmarks to measure real-world improvement.

## Setup and trace

In a fresh PowerShell process, check for `Profiler` and import it. Initialize
repository module discovery before importing the checkout being investigated.
If the profiler is unavailable, report the missing dependency; do not silently
substitute another tool.

```powershell
Get-Module -ListAvailable -Name Profiler
Import-Module Profiler -ErrorAction Stop
Init-LocalDev

# Testing a module and function
Import-Module .\src\modules\Persist\Persist.psd1 -Force -ErrorAction Stop
$Trace = Trace-Script -ScriptBlock {
    Find-Item -Path $PWD.Path -Name 'When.ps1' | Out-Null
}

# Testing a file
$Trace = Trace-Script -ScriptBlock {
    & .\path\to\file.ps1 -Foo -Bar
}
```

Replace the module, command, path, and workload with the target under
investigation. Import the intended module before tracing and verify its path
when multiple versions may be installed. `Trace-Script -Preheat` repeats the
workload before tracing; use it only when repeated execution is safe.

## Read the results

Start with compact views rather than expanding `Hits` or `CommandHits`:

```powershell
$Trace.Top50SelfDuration | Select-Object -First 15 |
    Format-Table SelfPercent, SelfDuration, HitCount, File, Line, Text -Wrap

$Trace.Top50HitCount | Select-Object -First 15 |
    Format-Table HitCount, SelfDuration, File, Line, Text -Wrap
```

Inspect the full report when needed, including entries outside the first table.
Use `$Trace.Top50Duration` for inclusive timings and `$Trace.AllLines` for
other lines. Check the source at the reported path and line before interpreting
a result. Self-duration excludes traced child work; inclusive duration can
include it, so do not add overlapping figures or attribute an entire pipeline
line to one cmdlet. Hit counts can include multiple events per line and need
not equal the number of input items. A closing brace or pipeline line may
receive attributed time without identifying the underlying operation.

## Validate improvements

1. Establish an untraced baseline using `Measure-Command`, with output handling
   and workload consistent across runs. Keep console printing outside the
   measured block.
2. Verify equivalent results and behavior, including ordering, errors, side
   effects, and predicates where relevant. A faster empty result is not an
   improvement.
3. Make one targeted change, run appropriate focused tests, and repeat
   untraced measurements. Warm up and vary run order when comparing approaches
   to reduce cache and startup bias.
4. Trace again to locate the next bottleneck; profiler percentages and traced
   durations are not a substitute for untraced benchmark results.

For repository tests, load the `pwsh-test-runner` skill and use its runner.
