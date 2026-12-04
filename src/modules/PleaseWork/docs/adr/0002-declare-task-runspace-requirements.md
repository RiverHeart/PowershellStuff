---
Status: accepted
---

# Declare task runspace requirements with TaskOptions

PleaseWork creates one disposable runspace for every task. Apartment-state needs
therefore belong to the individual task rather than to the executor or TaskFile as
a whole. Tasks declare such requirements with one `TaskOptions` attribute before
their script-level `param` block:

```powershell
test: {
    [TaskOptions(ApartmentState = 'STA')]
    param([string] $Path)

    # ...
}
```

`TaskOptions` is backed by a real `TaskOptionsAttribute` class loaded in the
PleaseWork definition environment. PleaseWork uses that class to validate the
attribute while parsing task declarations, captures the resulting option values
as plain Task Snapshot data, and removes the attribute from the executable task
body before applying those values to the task runspace. The implementation type
does not need to be forwarded into task execution runspaces. Unknown options and
invalid values are declaration errors. If no apartment state is declared,
PleaseWork preserves the runspace factory default; an STA requirement on a
platform that cannot provide STA fails before execution.

## Considered Options

- **Set every Windows task runspace to STA:** is simple but gives unrelated
  command-line and automation tasks a stricter, slower execution environment
  than they requested.
- **Infer STA from imported modules or task bodies:** could hide requirements,
  misclassify incidental WPF imports, and cannot reliably predict runtime
  framework use.
- **Require the attribute type in every task runspace:** would make isolated task
  execution depend on type visibility even though the metadata has already been
  consumed before the runspace is opened.
- **Parse a PleaseWork-specific attribute from the declaration AST:** keeps the
  syntax discoverable and PowerShell-like without requiring a globally visible
  implementation type.

## Consequences

Tasks must opt in to a non-default apartment state. Task options are metadata,
not task parameters, dependencies, or project-wide configuration. One `TaskOptions`
attribute is allowed per task so option precedence never becomes implicit.
Future options require explicit properties and validation rather than an
unvalidated hashtable.
