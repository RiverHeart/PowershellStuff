# Todo

## High Priority

- [x] Add `PSUseProcessBlockForPipelineCommand` equivalent rule.
- [x] Ensure that `VarAssignedButUnused` does not trigger for `{}.GetNewClosure` since we can't confidently state that a variable isn't being stored for later use.

## Low Priority

- [ ] Add Powershell v5 compat rule. `@{ foo = 'foo' } | select-object -ExpandProperty foo` fails to expand hashtable keys. Must cast to object via `([pscustomobject] @{ foo = 'foo'})` or use `(@{ foo = 'foo'}).foo` construct.
- [ ] Add optional `Maintainability` rule `ImplicitFunctionOutput` which directs users to use `Return` and `Write-Output` instead of relying on implicit output.
  - For advanced cmdlets, `Write-Output` would be expected in `Process` blocks.
  - For regular and advanced cmdlets, `Return` would be expected for the last object which would be implicitly returned unless it occurs within a loop control such as `do/while`, `while`, `for`, `foreach`, `foreach-object`, `@().ForEach()`.
- [ ] Check if a parameter supports wildcards via the 
- [ ] Add rules for improving path and wildcard parameter support.
  - [ ] Parameters named `LiteralPath` should use `[Alias('PSPath')]` and `ValueFromPipelineByPropertyName` if they use `ValueFromPipeline`.
  - [ ] Parameters named `-Name`, `Path`, `Filter`, `Include`, `Exclude*` should support wildcards and use `[SupportsWildcards]` to indicate wildcard support.
    - There are exceptions:
      - `New-Item -Name` so `New` verb cmdlets might be excluded.
      - Parameters with types such as `System.Uri`, `System.FileInfo`, and `System.DirectoryInfo` or coerced at bind time and do not expand globs.
      - Parameters decorated with `ValidatePattern()` validate literal strings.
  - Usage signals include calls to core cmdlets with parameters that support wildcards such as `Resolve-Path -Path` and `Get-ChildItem -Path` or operators such as `-like` and `-notlike` as well as parameters called by `[WildcardPattern]` methods.
  - Anything that supports `Path` should probably support a `LiteralPath` counterpart.
- [ ] Implement `AvoidObviousParameters` which discourages the use of path parameters for cmdlets like `Join-Path` and `Copy-Item` where the arguments are obvious and only contribute noise. Exceptions include commands that span multiple lines or use `-LiteralPath`.
- [ ] Investigate if there's a way to detect a leaked `$LASTEXITCODE` or an enforceable convention that protects against leaks.
  - For reference, PleaseWork had an issue where `Test-GitIgnoredPath` called `git check-ignore` which correctly returned exit code 1 meaning “not ignored” but caused the task to fail because nothing else set the exit code before the task finished.
- [ ] Implement `UnnecessaryArrayWrapper` quality rule.
  - Examples: `@(Foo).Count` | `foreach ($foo in @($foobar))`.
  - The foreach example is invalid however if it's being used to avoid mutating `$foorbar` during enumeration.
- [ ] In VSCode, I've noticed that automatic linking fails when the file name is longer than the terminal width and is wrapped onto a new line. Investigate if there's anything to be done about this or make a limitation note.
- [ ] When displaying findings, descriptions that are long can wrap, especially on small terminals. Investigate using `[Console]::WindowWidth` to calculate a gutter area so we can perform manual wrapping that keeps the gutter clean.
- [ ] Bare names in config can still match a local folder. The config reader keeps WPF as a name, but Resolve-NitpickModuleSource runs the existence check later. If the folder you run from contains a WPF folder, that folder is used instead of the installed module. -Module has always behaved this way. Fixing it for config would mean passing "this came from config" through to that later step.
- [ ] Add a Nitpick (editor only?) that converts fully qualified types to shorthand and adds `using namespace` for it.
- [ ] Add Nitpick rules for the zero-element member-access and `ForEach-Object <MemberName>` / `-WhatIf` pitfalls above.
- [ ] Use the `Select-Object -First`/`-Last` + `StopUpstreamCommandsException` defect as a concrete test ground for PowerShell edition/version compatibility support in Nitpick: a rule (or rule category) that flags constructs known to behave differently, or outright break, across supported PowerShell versions/editions.
- [ ] Add Nitpick rule for using `return` in `Begin` and `Process` blocks.
- [ ] Add rule `ComparisonResultUsedAsAnExistenceTest` - `if ($Values -match $Pattern)` has the same filtering-versus-Boolean distinction. Deserves an explanation separate from an ordinary operator-style suggestion.
- [ ] Add rule `ArrayMutationDuringEnumeration` - Removing entries from a collection while directly enumerating that same collection. Start with obvious same-variable cases and known collection types; suggest enumerating a snapshot when appropriate.
- [ ] Add rule `InvalidHashtableAssignment` - `$Options += @{ Name = 'new' }` throws when `Name` already exists; it isn’t an overwrite/merge operation. Detect statically provable duplicate keys.
- [ ] Add rule `MatchesUsedTwiceWithoutSuccess` - `$Text -match $Pattern; Use-Value $Matches[1]` A failed match does not clear a previous `$Matches` value. Collection-input `-match` also does not populate it like scalar matching does. Should start with obvious local cases, no pretending to prove correctness across arbitrary control flow.
- [ ] Add rule `TryCatchNonTerminatingError` - `try { Get-Item -LiteralPath $Path } catch { recover }` `Get-Item` generally produces nonterminating errors and has no effective terminating-error policy. Awareness of `$ErrorActionPreference` required but code should function if run without a higher scope variable setting it. If catch defines errors we know to be terminating those could be ignored.
- [ ] Add rule `NativeCmdFailuresAreNotErrors` - `try { & git @Arguments } catch { # Assumes a nonzero exit code reaches here }`. This should be edition/version/policy-aware. PSv6+ have `$PSNativeCommandUseErrorActionPreference` so this is important for PSv5 compatibility. Checking `$LASTEXITCODE` only after another native commad has overwritten it may be worth detecting.
- [ ] Add rule `AvoidMyCommandPath` - `$MyInvocation.MyCommand.Path` used as the current script's path inside a function should be avoided and `$PSCommandPath` or `$PSScriptRoot` suggested when the intent is identifiable. Invocation metadata describes different things depending on where it's accessed.
- [ ] Add rule for **Null comparisons:** collection-sensitive $Value -eq $null, with precise explanations.
- [ ] Add rule for **duplicate branches:** a strong copy-and-paste bug signal.
- [ ] Add rules for **Unreachable statements:** after unconditional return, throw, or applicable loop control.
- [ ] Add rules for **Compatibility:** unsupported syntax, commands, parameters, and types for declared targets.
- [ ] Add quality rule for adding DefaultParameterSet when more than 1 parameter set is detected.
