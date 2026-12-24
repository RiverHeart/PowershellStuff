---
name: PowerShell Coding Style
description: This file describes the PowerShell coding style for the project.
applyTo: "**/*.{ps1,psm1,psd1}"
---

# Function Help Comments

- Write comment-based help **above** the function definition, not inside it.
- Document every parameter with `.PARAMETER`.
- Include at least one `.EXAMPLE` that can be run on its own and states the expected result or error.
    - For private helpers, note in `.NOTES` that examples run in the module's scope.
- Explain **why** the function exists when it isn't obvious from its name, such as the problem it prevents or the design decision it enforces. Put this in `.DESCRIPTION` or `.NOTES`, not only in external docs.
- Nested functions, test mocks, and local helpers can have minimal or no comment-based help unless they have complex behavior that requires explanation.

```powershell
# Correct
<#
.SYNOPSIS
    Does a thing.

.EXAMPLE
    <Explain how to do a thing>

    <Example Code>
#>
function Invoke-Thing { ... }

# Incorrect
function Invoke-Thing {
    <#
    .SYNOPSIS
        Does a thing.
    .EXAMPLE
        <Example Code>

        <Code Explanation>
    #>
}
```

# Param Block Formatting

- Use the following formatting for param blocks, with each parameter on its own line and attributes properly aligned for readability.
- If a `[Parameter()]` arg would take a boolean, include or exclude the name to indicate true and false. For example, instead of `[Parameter(Mandatory=$true)]`, use `[Parameter(Mandatory)]`.

```powershell
param(
    [Parameter(Mandatory,ValueFromPipeline)]
    [ValidateNotNullOrEmpty()]
    [string] $InputObject,

    [Parameter(Mandatory)]
    [ValidateSet('A', 'B')]
    [string] $Mode,

    [switch] $OptionalParam
)
```
