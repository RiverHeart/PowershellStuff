> [!WARNING]
> This project is functional but under development. Breaking changes may be made without notice.

-----

<div align="center">

# Nitpick

[Install](#installation) • [Documentation](./Docs/Manual.md) • [PSGallery](https://www.powershellgallery.com/packages/Nitpick)

![AI Assistance](../../../.github/badges/ai-disclosure.svg)
</div>

## Table of Contents

* [Introduction](#introduction)
* [Examples](#examples)
  * [Analysis](#analysis)
  * [Remediation](#remediation)
  * [Formatting](#formatting)
* [Why Not Use PSScriptAnalyzer?](#why-not-use-psscriptanalyzer)
* [PSScriptAnalyzer Integration](#psscriptanalyzer-integration)
* [Feature Comparison](#feature-comparison)
* [Dependencies](#dependencies)
* [Installation](#installation)
* [Similar Projects](#similar-projects)

## Introduction

Nitpick is a linter and formatter for PowerShell code, written in PowerShell itself, which cares first and foremost about the correctness and maintainability of your code, not trivia like which verbs you use. For the developer experience, Nitpick seeks to be easy and intuitive to use, to reduce false positives, and to make fixing real issues simple and convenient.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Examples

### Analysis

Analyze a given piece of code for violations.

```powershell
Start-Nitpicking -Script {
    param([Parameter(Mandatory=$true)] $MyParam)

    if (-not ('foo' -is [string])) { Write-Host "Not a string" }

    $Map = @{ one = 1; two = 2; three = 3 }
    foreach ($Key in $Map.Keys) { if ($Key) { $Map.Remove($Key) } }
}
```

**Output**
```
<ScriptBlock>
  2:22  information  Nitpick/ParameterAttributeBooleanLiteral  Avoid assigning Boolean values to Parameter attribute arguments
  4:9   information  Nitpick/TypeTestWithUnaryNot  Uses '-not (<expression> -is <type>)' instead of '<expression> -isnot <type>'.
  7:47  warning      Nitpick/CollectionMutationDuringEnumeration  This mutation of '$Map' may invalidate the live foreach enumerator. Enumerate a snapshot (for example, @($Map.Keys)) or defer mutations until after the loop.

3 findings (1 warning, 2 information) across 1 target in 785 ms
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Remediation

Apply automatic fixes to a piece of code.

```powershell
Start-Nitpicking -FixMode Apply -Script {
    param([Parameter(Mandatory=$true)] $MyParam)
}
```

**Output**
```plaintext
<ScriptBlock>
  2:31  Use '[Parameter(Mandatory)]' instead of assigning it $true.
    2 | -     param([Parameter(Mandatory=$true)] $MyParam)
      |                                 ^^^^^^
      | +     param([Parameter(Mandatory)] $MyParam)

  1 correction applied in memory.

1 finding (1 information; 1 corrected, 0 unresolved) across 1 target in 488 ms
```

Use `Start-Nitpicking -Path .\src -Format` to apply safe Formatting-category
fixes to files, or `-Category Formatting -FixMode Preview` to preview them.
Formatting also standardizes ordinary line-comment markers and inline-comment
separators while preserving directives, block comments, comment-based help, and
Nitpick suppression comments.

`Nitpick/MissingProcessBlock` warns when a pipeline-bound parameter has no
process block. It recognizes bare pipeline-binding arguments, `$true`, and nonzero numeric
literals; other constant expressions are not evaluated. Intentional alternative
input processing can be suppressed with the qualified rule ID.

`Nitpick/UnreachableBooleanCondition` reports contradictory `if` conditions
involving a Boolean variable assigned earlier in the same statement block. It
checks the first `if` clause using variable references, `-not`, `-and`, and
`-or`; it does not attempt general control-flow analysis or infer indirect
runtime variable changes.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Why Not Use PSScriptAnalyzer?

Within the PowerShell community, PSScriptAnalyzer (PSSA) has been the linter of choice for many years now. In fact, I use it every time I work in VSCode via the Powershell Extension. PSSA clearly delivers value and can do things that Nitpick cannot now or may ever do. The issue isn't that it lacks value, but I find myself too often frustrated with the default rules and workflow it imposes.

Several rules enforce broad conventions without enough context to distinguish a mistake from a deliberate design. For example, unused parameters can be required by a callback interface, positional arguments can improve readability, and proxy functions can intentionally shadow built-in commands. Other diagnostics struggle with code whose meaning depends on module scope or runtime composition.

When those findings show up, you have to choose between suppressing them, living with them if they can't be suppressed, or disabling a useful rule. Linters aren't perfect, false positives will happen, which is why being able to suppress them is just as important as finding actual problems. Linters are frequently added to CI pipelines but you can't gate on something that produces false positives, so living with them isn't an option.

Attributes weren't designed for the role they play in suppressing rules. They are awkward to place, finicky to use, verbose, don't regularly occur near the code they apply to, and stick out like a sore thumb because they aren't comments so syntax highlighting gives them the same weight as everything else.

Integrating findings into task runners requires additional handling; and although object-oriented output is great for automation, they do not make good use of terminal real estate when rendered into tables. Some limitations matter especially when developing custom rules and working with test files containing intentionally invalid examples.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## PSScriptAnalyzer Integration

Nitpick does not require PSScriptAnalyzer for normal use, tests, or debugging.
The optional `Nitpick.ScriptAnalyzer` module adapts Nitpick's built-in rules to
PSScriptAnalyzer's custom-rule contract:

```powershell
Invoke-ScriptAnalyzer `
    -Path .\Example.ps1 `
    -CustomRulePath .\Nitpick.ScriptAnalyzer.psd1
```

Use the adapter manifest for `-CustomRulePath`; `Nitpick.psd1` is intentionally
not a PSScriptAnalyzer custom-rule source. The adapter preserves single-edit
suggested corrections and omits multi-edit corrections rather than splitting an
atomic Nitpick fix.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Feature Comparison

Below is a quick overview of the key differences between PSScriptAnalyzer and Nitpick.

| Criterion | PSScriptAnalyzer | Nitpick | Explanation |
| :---      | :------: | :--------: | :--- |
| **Core Language** | C# | PowerShell |  |
| **Built-In Ruleset** | 75 Rules | 31 Rules |  |
| **VSCode Integration** | Yes | Working on it | Unfortunately, I can't tightly integrate Nitpick with VSCode for squigglies but there are a few options available. 1) Use [tasks.json](../../../.vscode/tasks.json) to define linting and formatting to shortcuts so you can map them in your `keybindings.json`. 2) Use the [Nitpick.ScriptAnalyzer](../Nitpick.ScriptAnalyzer/) module to bridge the gap between Nitpick and PSSA. 3) Run Nitpick from the Powershell Extension terminal with `-FixMode Guided` to drive the editor. |
| **VSCode Debuggable** | No | Yes | ScriptAnalyzer isn't available from the VSCode Powershell Extension |
| **Configuration File** | Yes | Yes | See the [Manual](./Docs/Manual.md). |
| **Rule Categories** | No | Yes | |
| **Rule Scoping** | No | Working on it |  |
| **Nested Module Support** | No | Yes | See the [Manual](./Docs/Manual.md#rule-modules-in-configuration) for details. |
| **Errors On Failures** | No | Yes | ScriptAnalyzer doesn't throw for failures so Powershell task runners have to call it from a subprocess with `-EnableExit` or sort through the objects and throw itself. |
| **Text Mode** | No | Yes | Text mode returns text instead of objects, formatted like regular linter output. This is the default for Nitpick. |
| **Comment based suppression** | No | Yes | Nitpick doesn't support attribute based suppression like ScriptAnalyzer but attributes have little practical benefit over comments for code suppression. |
| **Code Formatting** | Yes | Yes | While more mature, PSSA's `Invoke-Formatter` doesn't support custom rules. |

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Installation

To install Nitpick, run the following command. Nitpick depends on AstEditor and Persist.

```powershell
Install-Module -Name Nitpick -Scope CurrentUser -Repository PSGallery
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Similar Projects

* [Specter](https://github.com/rjmholt/Specter)
