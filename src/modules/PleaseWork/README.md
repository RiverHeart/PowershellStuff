
> [!WARNING]
> Experimental project. Functional but APIs, syntax, and behavior may change without notice.

-----

<div align="center">

# PleaseWork

[Install](#installation) • [Documentation](./docs/Manual.md) • [PSGallery](https://www.powershellgallery.com/packages/PleaseWork)

![AI Assistance](../../../.github/badges/ai-disclosure.svg)
</div>

## Table of Contents

* [Introduction](#introduction)
* [Usage](#usage)
  * [Task Definitions](#task-definitions)
  * [Task Invocation](#task-invocation)
  * [Task Parameters](#task-parameters)
  * [Task Options](#task-options)
* [Installation](#installation)
* [Similar Projects](#similar-projects)

## Introduction

```
"Life is not so short but that there is always time enough for courtesy."  
     — Ralph Waldo Emerson
```
\
Please Work is a small PowerShell task runner with makefile-like task declarations. It was born of a desire for a good task runner for PowerShell. Unlike other PowerShell task runners, PleaseWork uses a simple DSL syntax instead of making everything a function and runs all tasks in their own runspace instead of at script scope for isolation.

The name is a tongue-in-cheek reference to the bargaining stage of grief we all experience after trying to get something to work for too long, usually after percussive maintenance and profuse swearing has failed us. It also amuses me how polite the commands are (`please help`, `please build`).

## Usage

### Task Definitions

Tasks are declared in a `taskfile.ps1` file and defined as `name: dependencies { body }`. Comments placed directly above a task are included as a description when running `please help`.

Below is a minimal example of a taskfile. For a production example, refer to [PleaseWork's own taskfile](https://github.com/RiverHeart/PowershellStuff/blob/main/src/modules/PleaseWork/taskfile.ps1).

**taskfile.ps1**
```powershell
# Run tests
test: {
    Write-Output "Testing"
}

# Run the linter
lint: {
    Write-Output "Linting"
}

# Clean the build artifact directory
clean: {
    Write-Output "Cleaning"
}

# Build the thing
build: clean {
    Write-Output "Building"
}
```

### Task Invocation

Below are some examples of running tasks. As long as you use `taskfile.ps1` as the name, PleaseWork will automatically invoke it when you pass `please <taskname>`. If you are in a subdirectory, PleaseWork will search upwards for the first taskfile it can invoke.

```powershell
Import-Module PleaseWork

please              # Run the default task
please build        # Run a specific task
please help         # Built-in task that displays task names and descriptions
please test -TaskFile ./AnotherTaskFile.ps1  # Run tasks in a specific taskfile
```

### Task Parameters

Tasks can declare parameters using `param` blocks. Selected task parameters participate
in normal PowerShell binding, auto-complete, type conversion, and attribute validation.

Task arguments are only passed to the requested task, not their dependencies.

```powershell
build: {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Debug', 'Release')]
        [string] $Configuration,

        [switch] $Force
    )

    dotnet build --configuration $Configuration
}

please build -Configuration Release -Force
```

### Task Options

Tasks can declare execution requirements before their `param` block. For
example, a task that hosts WPF or another STA-only API can request an STA
runspace:

```powershell
test: {
    [TaskOptions(ApartmentState = 'STA')]
    param([string] $Path)

    # Run STA-dependent work.
}
```

`ApartmentState` accepts `STA` or `MTA`. Tasks without the option keep the
PowerShell runspace factory's platform default. PleaseWork validates task options
while loading the TaskFile and fails if a requirement cannot be met.

## Installation

PleaseWork can be installed by downloading the project from GitHub or through the PowerShell Gallery.

```powershell
Install-Module PleaseWork -Scope CurrentUser -Repository PSGallery
```

## Similar Projects

* [Psake](https://github.com/psake/psake)
* [Invoke-Build](https://github.com/nightroman/Invoke-Build/)
