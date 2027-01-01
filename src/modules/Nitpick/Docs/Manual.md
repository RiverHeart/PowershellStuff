# Nitpick Manual

The thing you hoped you've never have to read.

## Table of Contents

* [Project syntax policy](#project-syntax-policy)
* [Formatting](#formatting)
* [Rule enablement](#rule-enablement)
* [Rule modules in configuration](#rule-modules-in-configuration)
* [In-memory configuration](#in-memory-configuration)
* [Rule settings and line length](#rule-settings-and-line-length)
* [Descriptor invocation context](#descriptor-invocation-context)
* [Whole-target rule suppression](#whole-target-rule-suppression)
* [Guided navigation](#guided-navigation)
* [Run statistics](#run-statistics)
* [Source-oriented rules](#source-oriented-rules)
* [Accepting script input](#accepting-script-input)
* [Standalone finding identity](#standalone-finding-identity)
* [Command metadata snapshots](#command-metadata-snapshots)
* [Built-in Rules](#built-in-rules)

When a pipeline supplies no paths, `Start-Nitpicking` produces no output.
Supplied paths must still select at least one file after filtering; invoking
`Start-Nitpicking` without a pipeline or path analyzes the current directory.
Rule and configuration validation still occurs for an empty pipeline.

## Project syntax policy

Nitpick searches upward from the current filesystem directory for the nearest
`nitpick.psd1` or `nitpick.config.psd1`, including the filesystem root. One
configuration applies to every file and fragment target in an invocation;
target paths do not change discovery. Configurations are not merged. In the
same directory, `nitpick.config.psd1` takes precedence. A recognized PowerShell
module manifest named `nitpick.psd1` is skipped, and discovery continues upward.

The file may specify syntax policy, rule packages, settings and enablement:

```powershell
# nitpick.psd1
@{
    Compatibility = @{
        PowerShell = @{
            MinimumVersion = '5.1'
        }
    }
}
```

```powershell
Start-Nitpicking -Path .\src -ConfigFile .\nitpick.psd1
```

`-ConfigFile` explicitly selects a PSD1 file of any name instead of discovering
one; relative paths resolve against the caller's current PowerShell location.
`-ConfigData` likewise bypasses discovery, and `-ConfigData @{}` requests no
project configuration. With neither parameter, no configuration is applied
when no file is found or the current location is not a filesystem directory.
The selected configuration is loaded once per invocation. Missing explicit,
unreadable, malformed, or unsupported files terminate before target processing.
Only use trusted configurations: they can request rule packages that import code.

`MinimumVersion` is the oldest supported PowerShell **syntax** version, not a
list of runtimes or a guarantee about commands, .NET APIs, editions, or platforms.
The configuration accepts two-component strings from the supported catalog:
`5.1`, `6.0`, `6.1`, `6.2`, and `7.0` through `7.6`. Unknown keys and versions
are errors.

The detection-only `Nitpick/AvoidUnsupportedTernarySyntax` rule reports
ternary expressions when the declared minimum is below `7.0`. It offers no
correction. With no policy or a minimum of `7.0` or later the rule is
inapplicable, rather than a clean compatibility certification. Checking a
minimum below `7.0` requires an analysis host running PowerShell 7 or later;
on Windows PowerShell 5.1, an applicable check terminates with
`NitpickUnsupportedAnalysisHost`. Whole-target suppression bypasses that check;
line and regional suppression do not.

Initial and candidate analysis receive the same project policy. Correction
producers should use it to avoid introducing incompatible syntax, and candidate
analysis reports violations from selected, applicable, unsuppressed rules. A
compatibility finding alone does **not** reject a correction: independent
enforcement of syntax policy when accepting corrections is deferred.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Formatting

Select rules by category with `-Category`; category patterns are case-insensitive,
support wildcards, and intersect with rule and editor-mode filters. `Formatting`
is separate from `Style`, which includes syntax preferences.
Use `-ExcludeCategory` to exclude matching categories after inclusion.
Unmatched exclusions are allowed; at least one rule must remain.

```powershell
# Preview formatting changes without writing files.
Start-Nitpicking -Path .\src -Category Formatting -FixMode Preview

# Apply safe formatting corrections to file targets.
Start-Nitpicking -Path .\src -Format

# Check which files would be changed.
Start-Nitpicking -Path .\src -Format -WhatIf
```

`-Format` selects the `Formatting` category and sets `-FixMode Apply`; it cannot
be combined with `-Category`, `-ExcludeCategory`, or `-FixMode`. It honors normal `ShouldProcess`
confirmation and applies corrections to in-memory `-Script` targets without
writing files. Rule exclusions and suppression directives still apply. The
default file filter remains `*.ps1`.

Formatting includes trailing whitespace, line-length detection, blank lines
between neighboring statements when either spans multiple lines, and comment
spacing. Ordinary line comments receive a space after `#`; inline comments require
at least two spaces before `#`, with each tab in that separator replaced by two
spaces. Existing extra spaces are preserved. Shebangs, PowerShell directives,
block comments, comment-based help, and Nitpick suppression directives are left
unchanged. Existing blank lines are retained, and comments attached to the
following statement stay with it. Line length is detection-only; `-Format` cannot
automatically wrap long lines.

Use `-Category Formatting -FixMode Off` to report without applying changes.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Rule enablement

Rules are enabled unless their metadata declares `Enabled = $false`.
Disabled rules remain discoverable through `Find-Nitpick`, but do not run by
default or through category selection alone. Select one explicitly with
`-IncludeRule` to opt in:

```powershell
Start-Nitpicking `
    -Path .\src `
    -IncludeRule Nitpick/PascalCaseVariableName
```

`New-Nitpick` and `Register-Nitpick` also accept `-Enabled` to override a
descriptor's metadata. Existing rules without this metadata remain enabled.

Configuration can override enablement without changing a rule's metadata:

```powershell
@{
    Rules = @{
        'Nitpick/PascalCaseVariableName' = @{ Enabled = $true }
        'Nitpick/TrailingWhitespace' = @{ Enabled = $false }
    }
}
```

Entries are exact qualified rule IDs. `Enabled` must be a boolean; unknown IDs
and non-boolean values are errors. It overrides descriptor metadata for default
selection; `-IncludeRule` can still explicitly select a disabled rule.
`-ExcludeRule`, category filters and editor mode continue to apply.

`Enabled` is reserved for selection and is not passed to the rule as a setting.
If a configured rule declares its own setting named `Enabled`, Nitpick reports an
error; rename that setting to avoid ambiguity. Other settings can appear beside
`Enabled` in the same rule entry.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Rule modules in configuration

A configuration can declare the rule packages a project uses, so callers don't
have to repeat `-Module` on every run:

```powershell
@{
    Modules = @(
        'WPF'                     # module name, resolved through PSModulePath
        '.\tools\MyRules.psd1'    # path, resolved from this file's directory
    )
}
```

`Modules` accepts one string or an array of non-empty strings. Relative paths
resolve from the configuration file's directory, regardless of the caller's
location; bare names are module names and may not contain wildcards. Configured
modules and `Start-Nitpicking -Module` are additive: built-in rules, configured
packages, and requested packages are all discovered together, and configured
rule settings are validated against that combined set. Use `-IncludeRule` and
`-ExcludeRule` to choose what runs, for example `-ExcludeRule 'Nitpick/*'` to
skip the built-in rules.

> [!WARNING]
> Declaring a module imports and runs its code. Only use configuration files
> from sources you trust, just as you would with `-Module`.

A file that looks like a PowerShell module manifest (it has `ModuleVersion`,
`RootModule`, or `GUID`) is rejected, so a module's own `.psd1` is not mistaken
for Nitpick configuration.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## In-memory configuration

Pass configuration as data with `Start-Nitpicking -ConfigData` instead of a
file with `-ConfigFile`. The two parameters can't be combined. `-ConfigData`
accepts either the hashtable a configuration file would contain or the output of
`New-NitpickConfiguration`, and is validated the same way as a file:

```powershell
Start-Nitpicking -Path .\src -ConfigData @{
    Rules = @{ 'Nitpick/LineLengthExceeded' = @{ MaximumLength = 100 } }
}
```

`New-NitpickConfiguration` validates configuration without running anything,
which is useful for tests and tooling. Pass the whole configuration with
`-Data`, or each section with `-Compatibility`, `-Modules`, and `-Rules`. Its
output can be passed to `-ConfigData` or back into `New-NitpickConfiguration`:

```powershell
$Data = ConvertFrom-PowerShellData -String "@{ Modules = 'WPF', '.\rules\Custom.psd1' }"
$Configuration = New-NitpickConfiguration -Data $Data -BaseDirectory .\build
Start-Nitpicking -Path .\src -ConfigData $Configuration
```

There is no file to resolve relative module paths from, so they require
`New-NitpickConfiguration -BaseDirectory`; without it they are rejected rather
than resolved from the current location.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Rule settings and line length

Rule-specific settings live beside, but separately from, project compatibility
policy in the same PSD1 file:

```powershell
@{
    Compatibility = @{
        PowerShell = @{ MinimumVersion = '5.1' }
    }
    Rules = @{
        'Nitpick/LineLengthExceeded' = @{ Enabled = $true; MaximumLength = 100 }
    }
}
```

`Start-Nitpicking -ConfigFile .\nitpick.psd1` validates configured rule
IDs and values before reading targets, including settings for known rules that
are excluded from the run. Unknown rules, misspelled setting names, malformed
schemas, and invalid or out-of-range values are errors.

Rule authors declare integer or string settings through command `-Details` metadata or
`New-Nitpick`/`Register-Nitpick -Settings`. A declaration requires `Type` and
`Default`, and may specify `Minimum` and `Maximum`:

```powershell
Settings = @{
    MaximumLength = @{
        Type = 'Integer'
        Default = 120
        Minimum = 1
    }
}
```

Values may be any integral CLR type that fits in `Int32`; Boolean, null, strings,
decimals, floating-point values, and out-of-range values are rejected. Each
predicate and producer receives only that descriptor's validated effective
settings in `Context.RuleSettings`, including defaults. The predicate and
producer receive independent context copies.

String settings use `Type = 'String'` and a string `Default`. They accept only
strings and do not support `Minimum` or `Maximum`.

Direct descriptor callers can override settings without a PSD1:

```powershell
$Rule.Invoke($Document, @{
    RuleSettings = @{ MaximumLength = 100 }
})
```

The raw `Measure-LineLengthExceeded` producer also accepts those settings through
`-Context`; it validates them against its own schema. Without coordinated
`RuleBehavior.OutputType`, it retains the existing standalone
`DiagnosticRecord` output convention.

Direct `Resolve-NitpickCorrectionProposal` callers with multiple rules instead
pass `-RuleSettings` keyed by qualified rule ID. This keeps one rule's values
from being exposed to another descriptor.

`Nitpick/LineLengthExceeded` is selected by default, even when no configuration file
is supplied. It emits one Warning and no correction for each physical line
longer than its `MaximumLength` (default 120). Measurement uses the complete
physical snapshot line, including trailing whitespace, and counts UTF-16 code
units: tabs count as one, and CRLF, LF, and CR terminators do not count. Comments,
multiline strings, and here-strings are checked as written. A final unterminated
line is checked; empty lines cannot exceed the positive minimum.

When a submitted fragment intersects a long physical line, Nitpick measures the
complete snapshot line but anchors the finding within the fragment's overlap.
Thus source outside a fragment can contribute to the warning without producing
an out-of-fragment location. The line rule and trailing-whitespace rule analyze
the same original snapshot independently. For example, 118 content units plus
three trailing spaces trigger both rules at a 120-unit limit; if whitespace
trimming is selected and succeeds, candidate analysis no longer reports the
line-length warning, while original finding counts retain both detections.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Descriptor invocation context

Rules invoked through a descriptor's `Invoke` method receive a fresh, recursively
isolated context when they declare a `Context` parameter. Caller dictionaries,
nested values, and attached ETS members are not shared across invocations.
Supported context data is string-keyed dictionaries, one-dimensional arrays,
null, strings, Booleans, CLR numeric values, and `System.Version`. Unsupported
objects, cycles, and invalid reserved metadata terminate with
`NitpickInvalidContext`.

Legacy `Caller`, `File`, and `RuleBehavior` values are preserved. Added metadata
includes `Policy` (empty by default), `TargetKind`, nullable `TargetPath`, and
`AnalysisHost.PowerShellVersion`. A descriptor also receives only its own
validated `RuleSettings`, with declared defaults applied. Only a file-backed
`AstDocument` establishes file identity; a ScriptBlockAst's file provenance does
not.

Direct context may declare
`Policy.Compatibility.PowerShell.MinimumVersion` as a supported major/minor
string or two-component `System.Version`. Supported releases are `5.1`, `6.0`,
`6.1`, `6.2`, and `7.0` through `7.6`; the value normalizes to `System.Version`.
`Start-Nitpicking` loads an explicit configuration and propagates its normalized
policy to initial and candidate analysis. Direct
`Resolve-NitpickCorrectionProposal` callers can pass the same policy with
`-Context`; the resolver does not load configuration on their behalf.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Applicability and execution outcomes

Rules may declare `Applicability` (a ScriptBlock receiving one `IDictionary`
context argument) and `MinimumAnalysisHostVersion` (a positive, two-component
`System.Version`). Command-backed rules declare them through `-Details`;
`New-Nitpick` and `Register-Nitpick` accept explicit overrides. Omission preserves
declarations; explicit `$null` clears them, including when a descriptor is
reconstructed for an unrelated metadata override. Explicit registration overrides
also update an already registered instance of the same callable.

```powershell
$Rule = New-Nitpick `
  -Name ProjectCheck `
  -Source Example `
  -Callable {
    param($ScriptBlockAst)
    # Inspect the target here.
  } `
  -Applicability {
      param([System.Collections.IDictionary] $Context)
      $Context.Policy.Count -gt 0
  } `
  -MinimumAnalysisHostVersion ([version] '7.0')

$Document = New-AstDocument -InputObject '# example'
$Outcome = $Rule.InvokeWithResult($Document, @{})
$Outcome.Status  # Inapplicable: no policy was supplied.
$Outcome.Results.Count  # 0
```

For a compatibility rule, its predicate can read
`$Context.Policy.Compatibility.PowerShell.MinimumVersion` and compare the
normalized version with the syntax feature's introduction version. Put source
inspection in the producer, not the predicate. Producers that offer corrections
can inspect the same policy through their optional `IDictionary Context`
parameter; descriptor invocations isolate each predicate and producer context.

Each dispatch evaluates the predicate once with an isolated context. Exactly one
actual Boolean is required; false returns `Inapplicable` without running the
producer or checking host prerequisites. If true or absent, the dispatcher checks
the actual host, then executes the producer with a separate context copy and
returns `Executed`, even when no findings were produced. Existing `Invoke`
overloads enforce the same gates but return only the producer's `object[]` results.
`InvokeWithResult` also accepts an invocation-parameters dictionary.

Discovery validates declaration types without executing predicates or rejecting
rules whose host prerequisites are unmet. Invalid predicate output, predicate
errors, and unmet host prerequisites terminate with
`NitpickInvalidApplicabilityResult`, `NitpickApplicabilityFailed`, and
`NitpickUnsupportedAnalysisHost`, respectively. Calling a raw producer directly
bypasses these descriptor gates. The coordinator reports inapplicable rules on
the verbose stream without changing selected-rule totals or ordinary finding
output.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Whole-target rule suppression

Put a standalone directive in a file's leading comment/whitespace preamble:

```powershell
# nitpick disable-target Nitpick/ParameterAttributeBooleanLiteral -- Intentional fixture.
# nitpick disable-target WPF/*, */TrailingWhitespace
```

For a directly submitted ScriptBlock, put the directive at the start of its body:

```powershell
Start-Nitpicking -Script {
    # nitpick disable-target Nitpick/ParameterAttributeBooleanLiteral
    param([Parameter(Mandatory=$true)] $Name)
}
```

The target is the complete file or the ScriptBlock submitted through `-Script`,
not an arbitrary lexical scope. A nested ScriptBlock cannot declare whole-target
suppression when its enclosing file or block is being analyzed. If that nested
ScriptBlock is submitted separately, it becomes the target.

Selectors are qualified rule IDs, separated by whitespace or commas, and use the
same case-insensitive wildcard matching as `-ExcludeRule`. Use `*` to disable all
selected rules for that target. Unmatched qualified selectors are allowed; bare
rule names and command names are invalid. An optional whitespace-delimited `--`
introduces a reason.

Suppressed rules do not execute or offer corrections for that target. Other files
are unaffected, and selected-rule totals are unchanged. Fix modes read directives
again from candidate text, so an unsuppressed rule's edit can add or remove a
suppression. Suppression is not protection against edits by other rules.

Only single-line `#` comments are directives. Shebangs, comments, and whitespace
may precede them; any code token ends the preamble. Trailing directives, block
comments, and text inside strings cannot disable rules. In-memory source strings
use the same policy. AST fragments see only their own tokens, not surrounding
comments, and retain snapshot coordinates. Only the submitted ScriptBlock's own
opening `{` is exempt from ending the preamble. Directives must be on their own
line after it, before `param`, attributes, statements, or nested blocks.

Malformed or unsupported directives produce `Nitpick/InvalidSuppressionDirective`
Warning findings and are ignored as a whole. Neither these warnings nor
`Nitpick/PowerShellParseError` findings can be suppressed, even by `*`.
Invocation-level rule selection and validation still apply.

All five directive actions described in
[ADR 0002](Docs/adr/0002-comment-based-rule-suppression.md) are implemented.
PSScriptAnalyzer suppression behavior is unchanged.
The former `disable-file` spelling is unsupported; it is not an alias.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Line-specific suppression

Use `disable-line` in a standalone or trailing comment, or `disable-next-line`
in a standalone comment:

```powershell
-not ($Value -is [int]) # nitpick disable-line Nitpick/TypeTestWithUnaryNot -- Intentional.

# nitpick disable-next-line Nitpick/TypeTestWithUnaryNot
-not ($Other -is [int])
```

These actions use the same qualified selectors, wildcards, lists, and optional
reasons as `disable-target`. They may appear after code or inside nested blocks.
Only native findings whose `ViolationExtent.StartLineNumber` matches the physical
line are suppressed. A multiline finding is not suppressed just because another
part of its extent overlaps that line. `disable-next-line` covers exactly the
next physical line, even if it is blank or a comment; it does not seek a statement.

Unlike whole-target suppression, line suppression runs the producer and filters
its attributed findings before reporting, totals, severity thresholds, or automatic
and guided correction selection. All corrections on a suppressed finding are
excluded as complete fixes. Unsuppressed findings remain eligible, even if their
edits cross a suppressed line: suppression is not an edit-protection mechanism.
Candidate analysis reads directives and line positions afresh. For AST fragments,
comments outside the submitted extent cannot suppress findings inside it.
Parser errors and invalid-directive warnings remain unsuppressible.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Regional suppression

Use standalone `disable` and `enable` comments to change which rules report
findings over a region:

```powershell
# nitpick disable * -- Intentional fixture region.
-not ($First -is [int])

# nitpick enable Nitpick/TypeTestWithUnaryNot
-not ($Second -is [int]) # This rule reports again; other rules remain disabled.
```

Each directive takes effect on the next physical line. Rules start enabled, and
the last preceding matching `disable` or `enable` wins for each qualified Rule ID.
This is not a stack: repeated disables need only one matching enable. An unmatched
enable is a no-op; an unclosed disable extends to the end of the target. Selectors
support the same case-insensitive wildcards, lists, and reasons as other actions.

Regions are textual, not lexically scoped: entering or leaving a function or
ScriptBlock does not reset state. A separately submitted fragment starts enabled
and ignores directives outside its extent. Regional suppression uses the finding's
start line, runs producers, and excludes findings and their complete corrections
through the same policy as line suppression. Candidate snapshots recompute state.

`enable` never overrides `disable-target`, invocation-level `-ExcludeRule`, or
line-specific suppression. Parser errors and invalid-directive warnings cannot
be disabled. Trailing regional directives are malformed and warn; use
`disable-line` for trailing comments.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Guided navigation

`-FixMode Guided` applies Safe corrections like `Apply`, and prompts only when a finding
is undecided: it offers several corrections, or only non-Safe ones. When run in the
PowerShell extension's terminal with `$psEditor` available, the finding's violation range
is selected in the editor before the prompt. The chosen correction is applied as explicit
consent, including Review or Unsafe corrections; a blank answer skips the finding.
Navigation uses one-based Editor Services coordinates directly from finding extents,
including for a nested ScriptBlock or AST passed through `-Script`. All fix modes use
the complete parse-time snapshot's coordinates, but analyze and edit only the submitted
fragment. Script inputs are still applied only in memory; knowing a source file never
enables saving to it. Later disk changes are not tracked and can make navigation stale.
For file-sourced fragments the text header places `(fragment, lines N-M)` on its own
line above the bare path, preserving VS Code's native path and position linking.
Proposal `OriginalText` and `CandidateText` hold complete snapshots;
`OriginalFragmentText` and `CandidateFragmentText` hold the submitted fragment's text.
`Report.EffectiveText` continues to return only that fragment, including when no
correction is needed or validation fails. File targets and standalone strings retain
their existing output shape. Path filters apply to file selection, not explicit
`-Script` targets, even when those targets have source file provenance.

Guided mode requires an interactive host and terminates under `-NonInteractive`. In
`Apply` and `Preview`, undecided findings are counted in the summary with a hint to use
Guided. To make Guided your personal default, add
`$PSDefaultParameterValues['Start-Nitpicking:FixMode'] = 'Guided'` to your profile.

Plain strings have no exact source provenance and do not navigate. Navigation refers
to the original source location; it does not track subsequent editor changes or
launch VS Code from an ordinary PowerShell terminal.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Run statistics

`-StatisticsVariable` collects timing data while keeping the default text output,
including when `-NoSummary` is set. It takes a reference, so the variable must
already exist.

```powershell
$Statistics = $null
Start-Nitpicking -Path src -StatisticsVariable ([ref] $Statistics)

# Slowest rules across the run
$Statistics.Rules | Sort-Object AnalysisDuration -Descending | Select-Object -First 5

# Slowest targets
$Statistics.Targets | Sort-Object Duration -Descending | Select-Object -First 5
```

With `-Output Object`, the same data is also on the summary's `Statistics` property.

`Statistics.Targets` has one entry per target with `Path`, `Duration`,
`ParseDuration`, `AnalysisDuration`, `CorrectionDuration`, `ExecutedRuleCount`,
and `Rules`. A target that could not be read has no rule entries.

Each target's `Rules` entry covers one selected rule: `RuleId`, `Status`
(`Executed`, `Inapplicable`, `Suppressed`, or `PathExcluded`),
`AnalysisDuration`, `ReanalysisDuration`, and `FindingCount`. Durations include
the rule's applicability and settings checks. `ReanalysisDuration` is the second
pass that fix modes run against candidate text. It runs only for targets with a
selected correction, and is null otherwise.

`Statistics.Rules` rolls up `Executed` entries by rule: `InvocationCount`,
`AnalysisDuration` (cumulative), `AverageAnalysisDuration`,
`MaxAnalysisDuration`, `SlowestTarget`, `ReanalysisCount`, and
`ReanalysisDuration` (cumulative).

Statistics durations exclude time spent choosing corrections in Guided mode;
`NitpickSummary.Duration` includes it. The first rule or target can appear slower
because it pays one-time loading and caching costs.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Source-oriented rules

`NitpickRule` supports both root-`ScriptBlockAst` rules and document-wide rules
typed to receive `AstDocument`. `Start-Nitpicking` creates one document per target
and dispatches it directly to document rules; AST rules continue to receive the
document's selected AST. Correction reanalysis uses a fresh document for the
rendered snapshot. Document rules should not duplicate that target in context.
PSScriptAnalyzer entry points remain separate AST-based adapters.

`AstEditor\Find-AstScriptExtent` searches target text and returns snapshot-coordinate
extents suitable for both findings and detached edits. Use tokens, not enclosing AST
nodes, to distinguish meaningful token content from ordinary whitespace.

`Measure-TrailingWhitespace` is the native document rule;
`Measure-TrailingWhitespace` is its PSScriptAnalyzer adapter.
`Nitpick/TrailingWhitespace` reports trailing spaces and tabs, including blank
lines and an unterminated final line, without changing line terminators. It preserves
whitespace inside meaningful tokens, including strings, here-strings, and escaped
spaces/tabs. Expandable strings are conservatively protected in their entirety,
including interpolation. Comment whitespace is eligible for trimming. Candidates
from malformed snapshots are diagnostic-only, with no automatic correction.
Native execution includes nested scopes once; direct calls default to scope-local
analysis for PSScriptAnalyzer compatibility. Explicit fragments never edit outside
their submitted extent, and a fragment endpoint is not assumed to be a physical EOL.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Accepting script input

Import Nitpick before using `[Nitpick.ScriptBlockAstTransform()]` on a
`ScriptBlockAst` parameter. The attribute parses strings, extracts the AST from
script blocks, and lets existing ASTs pass through unchanged.

```powershell
using namespace System.Management.Automation.Language

Import-Module Nitpick

function Get-ExampleScriptAst {
    param(
        [Nitpick.ScriptBlockAstTransform()]
        [ScriptBlockAst] $Script
    )

    return $Script
}

Get-ExampleScriptAst -Script '$Value = 1'
```

## Standalone finding identity

Standalone findings require a qualified `RuleId` without inventing a namespace
from the implementing command. Choose the actual owning namespace, including `Local`
when appropriate:

```powershell
$Extent = { $Value = 1 }.Ast.EndBlock.Statements[0].Extent
$Correction = New-NitpickCorrection `
    -RuleId 'Local/AssignmentStyle' `
    -ViolationExtent $Extent `
    -ReplacementText '$Value = 2' `
    -FilePathOrContext '<ScriptBlock>'`
    -Description 'Replace the assignment.'

New-NitpickFinding `
    -RuleId 'Local/AssignmentStyle' `
    -ViolationExtent $Extent `
    -Message 'Prefer the replacement.' `
    -Severity Information `
    -ScriptPath '<ScriptBlock>' `
    -Explanation 'Standalone example.' `
    -Corrections $Correction
```

IDs must contain exactly a namespace and a local name separated by `/`, with neither
segment empty or containing path separators or wildcard syntax. `RuleId` is the sole identity on native findings and corrections. Diagnostic conversion derives PSScriptAnalyzer's local `RuleName` and `RuleSuppressionID` from the current ID.

**Breaking migration:** replace finding `-RuleName`/`-RuleSuppressionID` with a qualified `-RuleId`, and correction `-RuleName` with optional qualified `-RuleId`. Update native property access to `RuleId`. Constructors reject unknown hashtable keys, including the removed legacy identity fields, and the old positional finding constructor has been removed; use the finding helper or a hashtable with `RuleId`. Detached corrections may omit identity until coordinated execution; no namespace is inferred, and conflict diagnostics label such corrections `unattributed`.

A standalone finding does not stamp its corrections; supply their IDs separately as
shown above. During coordinated execution, Nitpick replaces producer-supplied identity
with the executing rule descriptor's identity on both findings and corrections.
Built-in rule producers now supply `Nitpick/...` IDs for standalone native findings
and corrections; WPF's supporting rule supplies `WPF/AvoidBlockingUI`. Their existing
ScriptAnalyzer diagnostic conversion still emits local names and suppression IDs.
External DiagnosticRecord-only scaffolds are not native producers and remain unchanged.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Command metadata snapshots

`NitpickCommandMetadata` models command metadata independently of a live
`CommandInfo`. Its `Parameters` contain `NitpickCommandParameterMetadata`
records, each with `NitpickCommandParameterBinding` records for individual
parameter sets. The records contain only data.

Create a JSON array of command snapshots for an installed module or the core
snap-in with:

```powershell
New-NitpickModuleStub -Name Microsoft.PowerShell.Core -Path .\Core.json
```

For a module outside `PSModulePath`, supply its manifest or module file path to
`-Name`, for example `-Name .\Example\Example.psd1`. Relative paths resolve
from the caller's PowerShell location. Cached stub refresh currently accepts
module names only.

The destination's parent directory must exist. Existing files are protected
unless `-Force` is supplied; `-WhatIf` does not perform discovery or write a
file. Discovery runs in a separate runspace and may import trusted modules and
execute their initialization or dynamic metadata code. This is isolation from
the calling session, not a security sandbox. The stub captures exported cmdlets
and functions but excludes dynamic parameters. Commands re-exported from nested
modules are attributed to the module being stubbed. Function records include
their actual source file and starting line when available; dynamically created
functions may not have a source file. Source line numbers for binary cmdlets are unavailable.
Stub generation does not analyze scripts.

To create or refresh a cached stub, run:

```powershell
$Stub = Update-NitpickModuleStub -Name Microsoft.PowerShell.Core
```

By default, the cache is `$HOME\.cache\nitpick`; use `-CacheDirectory` to
choose another filesystem directory. The returned file identifies the module
version and PowerShell edition and version. Refresh first generates and
validates a temporary stub, then uses Persist to lock and atomically replace
the cached file. Persist retains a `.lock` file for each cached item.
`-WhatIf` does not
perform discovery or create files. Cache refresh is explicit and has the same
module-code execution risks as stub generation. Locate a validated existing
snapshot without discovering or importing the module:

```powershell
Get-NitpickModuleStub -Name Microsoft.PowerShell.Core
```

Lookup uses the current PowerShell edition and full version. If multiple module
versions match, specify `-Version`; a missing or invalid stub is an error
with refresh guidance. Lookup does not create or refresh the cache.

Nullable values represent information that is not available. In particular,
`StartLine` can be unknown for a binary command, and a null `ValidateSet`
means no literal set was captured, not that no validation exists. A null
`Position` does not prove a parameter is non-positional. A null collection
means it was not captured; an empty collection means it was captured as empty.
The nullable binding flags distinguish unknown from explicitly true or false.
For functions, `IsAdvancedFunction` records whether advanced binding is enabled,
and `HasDynamicParameterBlock` records whether the function has a `dynamicparam`
block. These fields are null for cmdlets or when unavailable, and absent in older
stubs; neither case proves that dynamic parameters cannot occur.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Built-in rules

Nitpick includes these rules for common PowerShell value-semantics mistakes:

- **PascalCaseVariableName** is disabled by default and may be enabled in
  configuration or selected with `-IncludeRule`. It ignores single-character,
  automatic, and preference variables, accepts
  uppercase acronym forms such as `$APIKey` and `$URL`, and offers safe fixes
  for alphanumeric names. Fixes involving non-alphanumeric characters require
  review because removing hyphens or underscores can change variable identity.

- **VarAssignedButUnused** excludes assignments to automatic and preference
  variables, as well as assignments within Pester `BeforeAll`,
  `BeforeEach`, `AfterAll`, and `AfterEach` blocks in files whose names end in
  `Tests.ps1`. Pester lifecycle blocks can share state across scriptblocks. It
  also excludes ordinary locals in a scope that creates a closure from a
  scriptblock literal: `GetNewClosure()` can capture locals without an explicit
  reference. Other private variables and assignments in other scopes remain eligible.

  `Get-PSAutomaticVariable` returns the static names shared by these two rules,
  without dollar signs or variable values. The list includes names from
  different PowerShell versions and execution contexts.

- **InvalidCommandInvocation** checks a generated command stub for calls that
  appear to omit mandatory parameters or use unknown named parameters.
  Configure the explicit stub path:

  ```powershell
  Start-Nitpicking `
    -Script 'Test-ModuleManifest' `
    -IncludeRule Nitpick/InvalidCommandInvocation `
    -ConfigData @{
      Rules = @{
        'Nitpick/InvalidCommandInvocation' = @{
          StubPath = 'C:\stubs\Core.json'
        }
      }
    }
  ```

  Relative paths resolve from the current PowerShell location. Without a stub
  path, configure a cached stub instead:

  ```powershell
  $Config = @{
    Rules = @{
      'Nitpick/InvalidCommandInvocation' = @{
        ModuleName = 'Microsoft.PowerShell.Core'
        # ModuleVersion = '7.0.0.0' # required when multiple versions match
        # CacheDirectory = 'C:\stubs\cache'
      }
    }
  }

  Start-Nitpicking `
    -Script 'Test-ModuleManifest' `
    -ConfigData $Config `
    -IncludeRule Nitpick/InvalidCommandInvocation
  ```

  `StubPath` takes precedence over cache settings. Without either `StubPath` or
  `ModuleName` the rule is inapplicable unless other cache settings are supplied,
  which is an error. Invalid or missing stubs are errors. It matches
  unambiguous command names, module-qualified names, and aliases, and considers
  named arguments, parameter sets, and a conservative count of positional
  arguments. Unknown named parameters are reported only for advanced functions
  known to have no dynamic parameter block or remaining-arguments binding.
  Cmdlets, ordinary functions, and incomplete or older capability metadata are
  excluded from that check. Incoming pipeline input, splatting, ambiguous
  parameter names, the end-of-parameters marker, and stop-parsing syntax are
  excluded. Statically declared functions
  and simple alias definitions can shadow unqualified names; dynamic command
  resolution, dynamic parameters, and `$PSDefaultParameterValues` are not
  determined. Stubs can be stale; verify the call and refresh the stub when
  necessary. A finding is an intent warning, not proof the runtime call will
  fail or prompt. No automatic correction is offered.

- **AssignmentWithoutSuccessOutput** reports direct assignments from `[void]`
  casts, success-stream file redirections (including `$null`), and the built-in
  `Out-Null` command. Assignments to `$null`, compound assignments, other-stream
  redirects, and output merged into the success stream are excluded. The rule
  recognizes explicit local function and simple alias shadowing and checks the
  analysis session's command resolution, but cannot resolve dynamic changes in
  the target's execution environment. Nested control flow and subexpressions
  that may emit other values are not analyzed. No automatic correction is offered.

- **CollectionMutationDuringEnumeration** reports mutations inside `foreach` over the
  same collection, its live `.Keys`/`.Values` view, or `.GetEnumerator()`.
  This includes dictionary index/property writes (even updates to existing
  values), indexed writes to dictionary/list-typed parameters, and common
  mutating methods such as `Add`, `Remove`, and `Clear`. Enumerate a snapshot
  such as `foreach ($Key in @($Map.Keys))`, or defer changes until after the
  loop. Ordinary array index writes and `+=` reassignment do not invalidate
  the original array enumerator and are not reported.
  Matching covers variables and static property chains, not aliases, dynamic
  receivers, local type inference, or pipeline iteration. Unknown receiver
  methods are potential hazards, not proof of failure; explicitly concurrent
  parameter types are excluded. Nested deferred scriptblocks are not treated
  as loop-body mutations. Reachability and receiver reassignment are not
  analyzed. No automatic correction is offered.

- **EmptyCollectionMemberAccess** reports direct `@($Items.Property)` captures
  on array expressions, explicit array casts, and array-typed parameters in the
  current lexical scope. Empty arrays can contribute a null item rather than
  zero projected items. Prefer `@($Items | ForEach-Object { $_.Property })` when
  per-item projection is intended. Real collection properties (`Count`, `Length`,
  etc.), methods, dynamic member names, transformed output, and unknown receiver
  types are excluded. Local variable assignment inference, lists, and nested
  property-chain type inference are not supported yet. No automatic fix or null
  filtering is offered, and nonempty cardinality is not proven.

- **ArrayShapeLostThroughControlFlow** reports explicit array expressions emitted
  by branches of an `if` assigned directly to a variable. Output enumeration can
  turn an empty array into absent output and a singleton array into a scalar.
  Even `[array] $Items = if (...) { @() }` can leave the destination null.
  This is an intent warning, not proof of incorrect runtime behavior.
  Local assignments, arguments, redirected output, `return`, unary-comma-protected
  arrays, and outer array capture are excluded. Variable/list output and other
  control-flow or function-output boundaries are not analyzed yet.
  No automatic correction is offered.

- **MisleadingBooleanConversion** reports nonempty string literals cast to
  Boolean and string-literal defaults for `[bool]` parameters. PowerShell treats
  every nonempty string, including `'false'`, as `$true`; parse textual Boolean
  values when that is the intended meaning.

- **PossibleNullItemFromIndexedLookup** is an Information-level intent warning
  for all direct `@(indexed lookup)` captures, including `$Items = @($Map['Key'])`
  and parenthesized lookups. If the lookup returns explicit null, the capture
  contains one null item rather than zero items. The indexed type, missing-key
  status, and desired null policy are not inferred. Pipelines, presence guards,
  multiple statements, and transformed or redirected lookup output are excluded.
  Destination/expression `[array]` or `[object]` casts do not exempt the capture:
  typing does not specify whether null items are intended. No automatic fix is
  offered; use native suppression when null capture is intentional.

- **PossibleTypeResolutionFailure** reports shortened type names in code
  evaluated outside its original parse context when their resolution depends
  on an outer `using namespace` statement. It recognizes dynamic parameter
  blocks, namespace-dependent `OutputType` metadata on helpers called from
  `dynamicparam`, plus direct and simply assigned scriptblocks used with
  `.ToString()`, `AddScript()`, or
  `[scriptblock]::Create()`, and constant strings passed directly to the latter
  two APIs. Reparsed script text does not retain the original file's using
  context. Dynamic script construction, interprocedural assignment tracking,
  and automatic correction are outside the MVP's scope.

- **CollectionComparisonUsedAsAPredicate** reports equality comparisons against
  array expressions or explicitly collection-typed parameters when used as
  `if`, `while`, `do`, or `for` conditions. Collection comparisons filter and
  return matching elements; use `-contains` or `-notcontains` for membership
  tests. Variables whose collection type cannot be established are not reported.

- **IdenticalComparisonOperands** reports comparison operators whose two operands
  are structurally identical, accounting for parentheses, variable/member-name
  casing, and trivial formatting. Repeated command calls, method invocations,
  increment/decrement expressions, and other directly executable subexpressions
  are excluded because separate evaluations can produce different values.
  Findings are diagnostic-only because author intent cannot be proven.

- **EmptyCatchBlock** reports catch blocks containing no executable statements,
  including blocks that contain only comments or whitespace. Handle, log, or
  rethrow the error, or use native suppression when intentionally discarding it.
  No automatic correction is offered because the appropriate recovery depends
  on the surrounding operation.

- **MisleadingBreakContinueContext** reports `break` and `continue` in
  `ForEach-Object` callbacks when the callback has no language loop or switch
  that consumes the statement. `ForEach-Object` is a command rather than a
  language loop, so these statements can instead affect an enclosing control
  structure or terminate surrounding execution. Callback-local and explicitly
  labeled local loops are accepted; deferred scriptblocks and `-Parallel`
  execution are excluded.

- **SuccessStreamLeakage** reports directly emitted return values from a bounded
  set of mutation methods when the receiver's type and non-void return are
  statically known. For example, `ArrayList.Add` returns an index and
  `StringBuilder.Append`/`AppendLine` return the builder for fluent chaining;
  either return can leak from a function when the primary purpose is mutation.
  StringBuilder methods are type-scoped, and an emitted fluent chain is reported
  once at its outermost call. Assignments, `[void]` casts, conditions,
  pipelines, and redirections consume the value and are excluded. Unknown
  receiver types and void methods are not reported; no automatic correction is
  offered because returning status can be intentional.

- **StringArgToSwitchParameter** reports Boolean-like string literals such as
  `'false'` immediately following a switch parameter when the command's
  parameter metadata is available. The switch is enabled by its presence, and
  the string is a separate argument; use an explicit value such as
  `-Force:$false` to disable it.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Keeping a destination collection stable

Instead of assigning an `if`'s enumerated output to the destination, initialize
the destination separately and add the emitted items:

```powershell
$Items = [System.Collections.Generic.List[object]]::new()
$(if ($Condition) {
    Get-Something
} else {
    @()
}) | ForEach-Object {
    $Items.Add($_)
}
```

The empty branch invokes no callbacks. Explicit `$null` items still invoke the
callback and are preserved; filter them only when the application's contract
requires it. For a normal array, initialize `$Items = @()` separately and use
`$Items += $_`, noting the repeated allocation/copying cost.

Outer `@(if (...) { ... })` is another option for an array-of-output contract:
it captures zero/one/many items as an array, but does not preserve the identity
or nesting of each emitted collection. Unary comma preserves an array as a
single output object and therefore expresses a different contract.
`-as [array]` does not normalize absent output to an empty array.
A missing hashtable key evaluates to an explicit null item; use `ContainsKey()`
when absence should produce no output instead of treating it as a null value.

For example, preserve a present null value while omitting a missing key:

```powershell
$Items = @(
    if ($Map.ContainsKey('Key')) {
        $Map['Key']
    }
)
```

If null items are intentional, document that policy with suppression:

```powershell
$Items = @($Map['Key']) # nitpick disable-line Nitpick/PossibleNullItemFromIndexedLookup -- Null is a valid item.
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>
