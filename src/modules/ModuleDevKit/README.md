> [!WARNING]
> This project is functional but under development. Breaking changes may be made without notice.

-----

<div align="center">

# ModuleDevKit

[Install](#installation) • [Documentation](./docs/Manual.md) • [PSGallery](https://www.powershellgallery.com/packages/ModuleDevKit)

![AI Assistance](../../../.github/badges/ai-disclosure.svg)
</div>

## Table of Contents

* [Introduction](#introduction)
* [About](#about)
  * [Packaging](#packaging)
  * [Testing](#testing)
  * [Local Development Bootstrap](#local-development-bootstrap)
* [Getting Started](#getting-started)
  * [Installation](#installation)
  * [Basic Workflow](#basic-workflow)

## Introduction

ModuleDevKit is a project which aims to improve the developer experience of authoring PowerShell modules. To this end, it provides tools for building, packaging, and managing Powershell projects. It achieves this by adding `Nitpick` and `PleaseWork` as dependencies so installation gives you access to a linter and task runner. New PowerShell module projects can be created by running `New-MDKProject` which creates files and folder structure for you. One of those files is a project file, `project.psd1`, which is intended for project management the same way `csproj` or `package.json` function in C# and JavaScript.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## About

### Packaging

For packaging, `Build-MDKModule` is all you need. Although I've never used [ModuleBuilder](https://github.com/PoshCode/ModuleBuilder), a popular module for developing modules, I have seen modules such as Pester do as it recommends and bundle all scripts into one mega `psm1` file. While there are legitimate reasons to do so, ModuleDevKit does not support this. Despite the many short-comings of PowerShell module design at a language level, I've found that dot sourcing separate files from the `psm1` file is workable. The issue that ModuleDevKit solves is helping you package only the files that you want to distribute. It does this by using the module manifest's `FileList` property as the source of truth for what to package.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Testing

For testing, `Invoke-MDKTest` provides a wrapper around `Invoke-Pester` that helps optimize token usage when working with LLM agents. Tests are critical for defending against regressions and creating a strong feedback loop for development and agents can effortlessly write hundreds of tests for you. The downside is that when an agent runs all those tests they'll generate an immense amount of noise, polluting the context window and burning tokens. `Invoke-MDKTest` solves that problem by suppressing all success output so agents can focus on addressing failures in the code they generate.

It also helps out with cross-edition testing since invoking powershell from pwsh removes the user module path for some inexplicable reason which breaks module discovery.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Local Development Bootstrap

There are a couple problems with testing modules in PowerShell. The first is that you want your development modules to load before regular versions when testing. The second is that if you want to test your module against Desktop and Core editions they need to be discoverable from both. The solution to these problems is adding a PowerShell edition agnostic module path to your profile.

```powershell
$DevRepo = 'C:\Repos\PowershellStuff\src\modules'
if ($DevRepo -notin $env:PSModulePath.Split(';')) {
    $env:PSModulePath = "$DevRepo;$env:PSModulePath"
}
```

Now when a PowerShell session starts you'll have immediate access to your development modules.

If you use an LLM agent there is, of course, one other issue. The tool an agent uses to run PowerShell code passes `-NoProfile` meaning you can't rely on your `$PROFILE` to populate a non-standard module path. To deal with this, `ModuleDevKit` provides an `Install-MDKBootstrap` cmdlet which installs a small script module called `MDKBootstrap` into the user module path of each PowerShell edition. This helper module provides the globally discoverable cmdlet `Init-LocalDev` cmdlet which prepends all paths in a user level environment variable `$env:PSModulePathExtra` to `$env:PSModulePath`.

```powershell
Install-MDKBootstrap
[Environment]::SetEnvironmentVariable('PSModulePathExtra', 'C:\Repos\PowershellStuff\src\modules', 'User')
```

With the setup complete, you can instruct the agent to run `Init-LocalDev` to update `PSModulePath` before any commands which deal with modules off the beaten path.

```powershell
Init-LocalDev
Invoke-MDKTest -Project TabCentral
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Getting Started

### Installation

To install ModuleDevKit, run the following command. Because ModuleDevKit depends on [Nitpick](https://github.com/RiverHeart/PowershellStuff/tree/main/src/modules/Nitpick) and [PleaseWork](https://github.com/RiverHeart/PowershellStuff/tree/main/src/modules/PleaseWork) those modules and their dependencies will be installed as well.

```powershell
Install-Module -Name ModuleDevKit -Scope CurrentUser -Repository PSGallery
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

### Basic Workflow

```powershell
New-MDKProject MyApp

please lint
please test
please build
please package
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>
