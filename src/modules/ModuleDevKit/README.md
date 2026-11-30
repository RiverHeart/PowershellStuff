> [!WARNING]
> This project is functional but under development. Breaking changes may be made without notice.

-----

<div align="center">

# ModuleDevKit

[Install](#installation) • [Documentation](./docs/Manual.md) • [PSGallery](https://www.powershellgallery.com/packages/ModuleDevKit)
</div>

## Table of Contents

* [Introduction](#introduction)
* [Installation](#installation)

## Introduction

ModuleDevKit is a project which aims to improve the developer experience of authoring PowerShell modules. To this end, it provides tools for building, packaging, and managing Powershell projects. It achieves this by adding `Nitpick` and `PleaseWork` as dependencies so installation gives you access to a linter and task runner. New PowerShell module projects can be created by running `New-MDKProject` which creates files and folder structure for you. One of those files is a project file, `project.psd1`, which is intended for project management the same way `csproj` or `package.json` function in C# and JavaScript.

For testing, `Invoke-MDKTest` provides a wrapper around `Invoke-Pester` that helps optimize token usage when working with LLM agents. Tests are critical for defending against regressions and creating a strong feedback loop for development and agents will happily write hundreds of tests for you. The downside to having so many tests is that when an agent runs them Pester will generate output for each test which pollutes the context window and burn tokens. `Invoke-MDKTest` solves this problem by suppressing all success output so agents can focus on addressing failures in the code they generate.

For packaging, `Build-MDKModule` is all you need. Although I've never used [ModuleBuilder](https://github.com/PoshCode/ModuleBuilder), a popular module for developing modules, I have seen modules such as Pester do as it recommends and bundle all scripts into one mega `psm1` file. While there are legitimate reasons to do so, ModuleDevKit does not support this. Despite the many short-comings of PowerShell module design at a language level, I've found that dot sourcing separate files from the `psm1` file is workable. The issue that ModuleDevKit solves is helping you package only the files that you want to distribute. It does this by using the module manifest's `FileList` property as the source of truth for what to package.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Installation

To install ModuleDevKit, run the following command. Because ModuleDevKit depends on [Nitpick](https://github.com/RiverHeart/PowershellStuff/tree/main/src/modules/Nitpick) and [PleaseWork](https://github.com/RiverHeart/PowershellStuff/tree/main/src/modules/PleaseWork) those modules and their dependencies will be installed as well.

```
Install-Module -Name ModuleDevKit -Scope CurrentUser -Repository PSGallery
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>
