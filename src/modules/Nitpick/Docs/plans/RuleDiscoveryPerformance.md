# Rule Discovery Performance

## Status

Phase 1 implemented. Phase 2 and the optional catalog experiment are still
proposed. Package discovery, registration, and invocation behavior are
unchanged by default.

## Context and baseline

[Find-Nitpick](../../Public/Interface/Find-Nitpick.ps1#L93-L135) acquires the
whole package before filtering. The [built-in manifest](../../Nitpick.psd1#L302-L336)
declares 31 rules. For each declared entry, [package acquisition](../../Private/Get-NitpickPackage.ps1#L88-L102)
checks the export and validates the signature with a manifest-attributed
diagnostic. [New-Nitpick](../../Public/Interface/New-Nitpick.ps1#L69-L127)
binds the callable and the constructor validates it again, then queries its
parameters a third time to locate `Details`
([constructor](../../Nitpick.psm1#L432-L485)). Standalone discovery already
validates only once: it prefilters exported `Test-*`/`Measure-*` commands
using runtime `.Parameters` and then calls `New-Nitpick`
([standalone path](../../Private/Get-NitpickPackage.ps1#L68-L85)).

Earlier PS7 profiling measured real warm discovery at **236.6 ms median**
(8 trials) and validation of 31 callables at **75.9 ms median**. A separate
PS7.6.11 probe (11 warm trials) measured **210.7 ms** for real discovery,
**62.6 ms** for one signature pass, and **45.2 ms** for separate `Details`
lookups. Both real runs produced 31 descriptors. These are measurements of
the current code, not predicted savings. Isolated costs and medians are not
additive.

## Phase 1: Reuse signature metadata for `Details`

1. Extend [the private signature result](../../Private/Resolve-NitpickDispatchSignature.ps1#L146-L169)
   with `HasDetails` from the normalized parameters already examined. Match
   the old predicate: case-insensitive actual name `Details` and type simple
   name `SwitchParameter`, not an alias or parameter-set name. Do not change
   the dispatch, `Context`, or `Details` validation rules.
2. Read that flag in the constructor for scriptblocks and AST-backed
   `FunctionInfo`. Keep the old lookup for `CmdletInfo` and other runtime
   metadata paths. [Parameter normalization](../../Private/Get-CallableParameter.ps1#L43-L136)
   deliberately uses different sources; runtime `.Parameters` can execute a
   `dynamicparam` block and surface common parameters. Function-declaration
   shorthand can also be visible to runtime metadata but absent from the
   validator's AST view. Do not unify these paths as part of this phase.
3. Keep `& $TargetCallable -Details` at the same construction point, once
   per descriptor when present. Do not memoize its output or skip it when
   overrides are bound. Preserve defaults, Details metadata, then explicit
   overrides (including null clears); preserve path scopes and the
   distinction between owner namespace and descriptive `Source`. Keep
   applicability and host checks at execution, and leave the
   [live `Context` lookup](../../Nitpick.psm1#L812-L839) alone: descriptors can
   have their callable replaced after construction.

Land this phase independently only if parity holds and the timing improves
reproducibly. If it meets the latency goal agreed before implementation,
stop here.

### Phase 1 results

Real built-in discovery preserved all 31 descriptors in order on PowerShell
7.6.11 and Windows PowerShell 5.1. The recorded error types and counts did
not change. The 166 focused tests passed on both editions.

In fresh processes with 20 timed calls after warmup, median `Find-Nitpick`
time went from **196 ms to 175 ms** on PowerShell 7 (159 ms on repeat) and
**253 ms to 202 ms** on Windows PowerShell 5.1. The coordinator benchmark
improved on 5.1, but did not show a repeatable improvement on PowerShell 7.

## Phase 2: Reuse declared preflight without broadening the binder

1. Keep export lookup and the current manifest-attributed `try`/`catch` in
   `Get-NitpickPackage`. Save the validated signature rather than discarding
   it. Keep processing one entry at a time; validation of later entries must
   not move ahead of earlier `Details` invocations.
2. Use a private construction path sharing the existing initializer. Hand
   it the signature and the exact `FunctionInfo` object that was validated,
   for AST-backed commands and valid namespace inputs already admitted by
   the current `New-Nitpick` binder. Leave the public command's parameters,
   validation, string lookup and override forwarding unchanged. If
   equivalence to the binder is uncertain, use the existing `New-Nitpick`
   call; do this for alias, cmdlet and other non-fast-path inputs. An alias
   can pass preflight but fail public `Callable` binding. Do not expose a
   public skip-validation argument or use module state to convey a signature.
3. Keep construction **outside** the signature catch. An absent export,
   incompatible signature, binder rejection, and failing `Details`,
   identity or settings validation are separate diagnostics. Preserve
   `Find-Nitpick`'s error forwarding and continuation with later packages
   under the caller's error preference. Preserve graph validation before
   imports, import scope, declaration order, owner attribution and the
   standalone prefilter. Do not cache signatures or descriptors by command
   name, rule ID, module path or version: those keys cannot identify the
   current implementation, module instance, closure or mutable metadata.

[Register-Nitpick](../../Public/Interface/Register-Nitpick.ps1#L140-L226)
must still discover when no callable is supplied, pass through a descriptor
without overrides, and reconstruct raw callables or descriptors with
overrides via the public binder. Keep identity/conflict checks after
construction. The [effective rule set](../../Private/Resolve-NitpickEffectiveRuleSet.ps1#L70-L140)
still merges discovered and registered descriptors; registrations remain
authoritative for their settings schemas.

Start Phase 2 only if Phase 1 leaves a material latency gap and profiling
still identifies duplicate validation as a significant cost. Stop after
Phase 1 if the private path cannot preserve public behavior or gives no
repeatable additional end-to-end gain.

## Acceptance and measurement

- Run the [package contracts](../../Tests/RulePackages.Contracts.Tests.ps1),
  [Find](../../Tests/Public/Interface/Find-Nitpick.Tests.ps1),
  [New](../../Tests/Public/Interface/New-Nitpick.Tests.ps1),
  [Register](../../Tests/Public/Interface/Register-Nitpick.Tests.ps1),
  [rule invocation](../../Tests/Private/NitpickRule.Tests.ps1), and
  [parameter normalization](../../Tests/Private/Get-CallableParameter.Tests.ps1)
  tests on PS7 and Windows PowerShell 5.1. Use real discovery for parity and
  timing, not the [test fixture](../../Tests/Support/RuleDiscoveryFixture.ps1)
  that reuses built-in descriptors.
- Compare all 31 descriptors in order, not just IDs: callable source/owner,
  dispatch type/name, descriptive and execution metadata, paths, flags and
  settings. Add focused call-count checks: Phase 1 removes the extra AST
  lookup; Phase 2 validates a fast-path entry once; `Details` still runs
  once per construction when declared, including after reacquisition or
  override reconstruction, and does not run when absent. Also check fresh
  module instances, no reconstruction on descriptor pass-through, and
  dispatch with and without `Context`.
- Pin missing export, incompatible signature, alias binder rejection,
  throwing and nonterminating `Details`, and invalid metadata separately.
  Compare message, error ID/category, continuation and `-ErrorAction Stop`.
  Cover a standalone candidate that passes the prefilter but fails strict
  validation, and an earlier entry whose `Details` runs before a later entry
  fails. `Find-Nitpick` should not return descriptors from the failed package.
  On 5.1, compare `-ErrorVariable` as well: the probe returned 31 rules and
  captured 155 `StopUpstreamCommandsException` objects; direct `New-Nitpick`
  captured none. Treat this as observable pipeline-control noise, not rule
  failures; investigate any change rather than replaying synthetic errors.
- Compare baseline, Phase 1, and Phases 1+2 in matched fresh processes, with
  the same checkout setup, dependencies, and PowerShell version. Use at least
  20 warm trials per variant after warmup, capture unformatted
  `@(Find-Nitpick -ErrorAction Stop)` output, verify parity, and report
  median and spread. Measure cold import, explicit declared and standalone
  acquisition, and a representative coordinator run separately. Use
  isolated timings only to explain results, not to calculate expected
  end-to-end gains.

## Separate experiment: explicit catalog with lazy construction

Prototype a versioned, opt-in manifest catalog in an internal harness. For a
small built-in subset, declare stable selector metadata (ID, category,
enabled/editor flags) alongside the export and owner. Validate the graph,
select against the index, then import as needed and run the existing
constructor only for selected rules. Compare catalog entries against actual
descriptors in CI; leave legacy packages and normal `Find-Nitpick` eager. Do
not add this experiment to the two optimization phases.

**Hypothesis:** with one of 31 rules selected, an index could avoid
most signature and `Details` work and potentially avoid importing an
unselected supporting module. Those savings are unmeasured; built-ins are
already loaded, and an unfiltered call would still materialize everything
and pay for index processing. In contrast, the two phases above aim to
remove duplicate work even during unfiltered discovery. Import-time
registration would mostly shift work into import and add lifecycle concerns,
rather than avoid materialization for selective queries.

**Tradeoff:** eager discovery runs metadata producers and reports invalid
declarations even for unselected rules. A lazy index changes those side
effects and when errors surface; static metadata can drift from runtime
`Details`. Coordinator use would also require preserving known-ID,
disabled-rule, conflict and settings-schema checks for unselected rules,
including registry precedence. For the experiment, benchmark one rule, no
matches, and all rules, and record those semantic differences explicitly.
Only consider a documented opt-in catalog contract if the selective gain
justifies the authoring and compatibility cost. Do not switch existing
packages or default discovery to it.
