# WPF PowerShell

> [!WARNING]
> Experimental project. Functional but APIs, syntax, and behavior may change without notice.

A code-first PowerShell DSL for building WPF desktop applications that doesn't require a single line of XAML.

The DSL optimizes for readability, expressing user intent, and reducing boilerplate. Define UI structure, behavior, and styling in one place using nested PowerShell syntax or spread those across a few helper files without rigid MVC or MVVM patterns.

## Table of Contents

* [Flagship Example](#flagship-example)
* [Who Is This For?](#who-is-this-for)
* [Why Use it](#why-use-it)
* [When Not To Use It](#when-not-to-use-it)
* [System Requirements](#system-requirements)
* [Project Status](#project-status)
* [Project Goals](#project-goals)
* [Getting Started](#getting-started)
* [Similar Projects](#similar-projects)
  * [Contemporary Projects](#contemporary-projects)
  * [Prior Art](#prior-art)
* [Documentation](#documentation)

## Flagship Example

The screenshot and trimmed code excerpt below of the [ImageViewer example application](./Examples/ImageViewer) should give you a sense of what you can produce and shows you what the general syntax looks like. While it's neither the greatest nor prettiest ImageViewer in the world it's not some trivial example of sticking an image in a box either. [It implements quite a lot of features](./Examples/ImageViewer/README.md#features) and shows what an actual Powershell application looks like.

![Image Viewer](./Examples/ImageViewer/ImageViewer.png)

```PowerShell
Import-Module ./WPF -Force

Import "./Examples/ImageViewer/ImageViewer.Styles.ps1"
Import "./Examples/ImageViewer/functions"

App 'Window' {
    $this.Title = 'Image Viewer'
    $this.WindowStartupLocation = [WindowStartupLocation]::CenterScreen
    $this.AllowDrop = $true
    $this.WindowState = [WindowState]::Maximized
    State @{
        IsFullScreen = $false
        IsFileLoaded = $false
        IsFitMode = $true
        ZoomLevel = 1.0
        RotationAngle = 0

        CurrentTheme = if (Get-WPFDarkModePreference) { 'Dark' } else { 'Light' }
        FileNavigator = $null
    }

    Use-WPFTheme -Name $this.Tag.CurrentTheme -Root $this

    Key 'Escape' {
        if (-not $this.Tag.IsFullScreen) {
            return
        }

        Set-WPFWindowFullScreen -IsFullScreen $false
        if ($this.Tag.IsFitMode) {
            Invoke-ImageViewerFitToWindow
        }
        $event.Handled = $true
    }

    # Use PreviewKeyDown so navigation still works when focused controls handle KeyDown internally.
    When PreviewKeyDown {
        param($sender, $event)

        switch ($event.Key) {
            'Left' {
                if (Test-ImageViewerShouldNavigate) {
                    Invoke-ImageViewerNavigate -Direction Back
                    $event.Handled = $true
                }
                break
            }
            { $_ -in @('Right', 'Space') } {
                if ($event.Key -eq [System.Windows.Input.Key]::Space -or (Test-ImageViewerShouldNavigate)) {
                    Invoke-ImageViewerNavigate -Direction Forward
                    $event.Handled = $true
                }
                break
            }
        }
    }

    Menu 'Menu' {
        $this.Height = 25
        Link IsFullScreen -To Visibility -Invert

        MenuItem '(F)ile/(O)pen' {
            Command 'Open' {
                $Window = Get-WPFWindow
                $FileName = Get-WPFFileSelection -Category Image -Window $Window

                if (-not $FileName) {
                    return
                }

                Invoke-ImageViewerLoadFile -FileName $FileName
            }
        }

        MenuItem '(V)iew/(F)ullScreen' {
            Command 'FullScreen' 'F11' {
                $Window = Get-WPFWindow
                $State = $Window.Tag
                $IsEnteringFullScreen = -not $State.IsFullScreen

                Set-WPFWindowFullScreen -IsFullScreen $IsEnteringFullScreen

                if ($State.IsFitMode) {
                    Invoke-ImageViewerFitToWindow
                }
            }
        }
    }

    Content {
        DockPanel 'MainPanel' {
            $this.LastChildFill = $true

            ScrollViewer 'ScrollViewer' {
                $this.VerticalScrollbarVisibility = [ScrollBarVisibility]::Auto
                $this.HorizontalScrollbarVisibility = [ScrollBarVisibility]::Auto
                $this.Background = 'Transparent'

                Image 'Viewer' {
                    $this.VerticalAlignment = [VerticalAlignment]::Center
                    $this.StretchDirection = [StretchDirection]::DownOnly
                }
            }
        }
    }

    Footer {
        StackPanel 'ButtonPanel' {
            $this.Orientation = [Orientation]::Horizontal
            $this.HorizontalAlignment = [HorizontalAlignment]::Center
            Link IsFullScreen -To Visibility -Invert

            Button 'BackButton' {
                Bind IsEnabled -To Window.Tag.IsFileLoaded
                When 'Click' { Invoke-ImageViewerNavigate -Direction Back }
            }

            Button 'ForwardButton' {
                Bind IsEnabled -To Window.Tag.IsFileLoaded
                When 'Click' { Invoke-ImageViewerNavigate -Direction Forward }
            }
        }
    }

    StatusBar {
        Link IsFullScreen -To Visibility -Invert

        StatusBarItem 'StatusFileItem' {
            Dock Left

            Label 'StatusFileLabel' {
                $this.Content = 'No image loaded'
            }
        }

        StatusBarItem 'StatusZoomItem' {
            Dock Right

            Label 'StatusZoomLabel' {
                $this.Content = '100%'
            }
        }
    }
} | Show-WPFWindow
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Who Is This For?

Primarily, GUI development beginners and PowerShell aficionados. Seasoned WPF developers are already at home with C#/XAML and would be unlikely to use this DSL.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Why Make This?

Many reasons, but a few big ones:

- WinForms' controls and styling are limited compared to WPF
- WPF requires too much ceremony.
- Non-trivial XAML *feels* overwhelming (to me).
- C# is powerful, but the tooling and boilerplate can make it feel heavy.
- I wanted to see if a Powershell DSL for WPF applications was possible. Turns out it is!
- If we're allowed to write legit apps in an interpreted language, like Python, I think it's only fair Powershell gets a shot.
- Web technologies are great in a lot of ways: browser sandboxing, cross platform, built-in accessibility features, ease of distribution via the internet and Electron, the simplicity of vanilla HTML/CSS/Javascript... and then there are all the issues with it, both as a technology and for developing applications, which I shan't bother to recount except to claim as motivation for wanting an enjoyable desktop app authoring experience.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Why Use It

- Build WPF applications directly in PowerShell.
- Keep UI layout, event handling, and style definitions close together.
- Reduce boilerplate compared to typical C#/XAML-first workflows.
- Keep setup friction low for beginners and prototyping.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## When Not To Use It

- You need cross-platform support.
    - [PSAvalonia](https://github.com/ironmansoftware/psavalonia) and [ConsoleGuiTools](https://github.com/RiverHeart/ConsoleGuiTools) show using Avalonia is possible. I don't have the motivation to pursue this currently but I have forked these projects just in case I need a reference implementation.
- You need to ship a standalone binary/exe. This project intentionally avoids third-party modules, so binary distribution is not a supported workflow.
- You team requires a XAML-first designer workflow.
- You need long-term API stability right now.
- You need a guarantee I'll work on this forever.
    - Microsoft seems to believe they own our computers more than we do. If I migrate to Linux full-time it'll make it difficult to work on this unless it turns into a work project or I pursue Avalonia as a backend target.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## System Requirements

- Windows OS
- PowerShell 5 or greater
- An editor
- WPF assemblies (typically available on Windows)

Since Windows PowerShell v5, PowerShell ISE (editor), and WPF come pre-installed on Windows, you already meet the system requirements.

For a more powerful editing experience, you can install [VSCode](https://code.visualstudio.com/download) with the PowerShell extension. When you open this project, you'll be prompted to install extensions recommended by it.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Project Status

Usable for experimentation and personal tools, still evolving.

**Current limitations:**

- Editor autocomplete is limited but growing. See [AutoComplete](./Docs/AutoComplete.md) for details
- Error reporting still needs improvement.
- Some DSL areas are more mature than others.
- Documentation is still catching up with implementation changes.
- No PowershellGallery for ease of installation.
    - Kind of pointless to go through the trouble if no one else is using this.
    - And I haven't decided on a name yet.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Project Goals

- Make a fun, practical, leaky abstraction.
- Favor convention over configuration.
- Optimize for user intent.
- Keep syntax easy to read and write.
- Keep barrier to entry low by staying compatible with PowerShell 5.
- Let users compose UI from regular functions rather than opaque tooling.
- Provide enough examples to prove real-world usefulness.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Getting Started

> [!NOTE]
> TODO: 
> - Move project details into the generated README
> - Focus more on installation... so uh `git clone`

Use `New-WPFProject` to generate a repeatable starter structure for new DSL apps.

```powershell
New-WPFProject MyApp
```

The generated project includes:

- `MyApp.DSL.ps1`
- `MyApp.Styles.ps1`
- `functions/`
- `images/`
- `README.md`

The starter `MyApp.Styles.ps1` now includes a native-ish default `Button` style and named palette styles:

- `PrimaryButton`
- `DangerButton`
- `GhostButton`

Apply named styles with `UseStyle`, for example:

```powershell
Button 'SaveButton' {
    UseStyle 'PrimaryButton'
    $this.Content = 'Save'
}
```

The generated non-bare `MyApp.DSL.ps1` also includes a tiny practical workflow starter:

- A task-name input (`TaskNameInput`)
- Save/Clear actions (`SaveTaskButton`, `ClearTaskButton`)
- Simple observable state feedback (`CurrentView`, `IsDirty`)

Specify a parent directory as the second parameter:

```powershell
New-WPFProject MyApp C:\Projects
```

Use `-Bare` for a more minimal starter without the default File menu shell:

```powershell
New-WPFProject MyApp -Bare
```

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Similar Projects

### Contemporary Projects

* **[WinUIShell](https://github.com/mdgrs-mei/WinUIShell) and [GliderUI](https://github.com/mdgrs-mei/GliderUI)**: Powershell modules by the same author that enable the creation of GUIs using WinUI and Avalonia respectively. While their project doesn't appear to provide anything like the WPF DSL, their UI examples look good, their supported frameworks are modern, and they've addressed the issue of running an interactive console and UI concurrently.

### Prior Art

I always knew that there were WPF PowerShell modules out there but I didn't think anyone had made a serious effort at a code first implementation. Most of what I've seen up till this point has just loaded XAML. While searching for more examples to DSL-ify I came across [this tutorial](https://learn.microsoft.com/en-us/archive/msdn-magazine/2011/july/msdn-magazine-windows-powershell-with-wpf-secrets-to-building-a-wpf-application-in-windows-powershell) which uses a `WPK` module. Turns out there were a few projects that attempted what I'm playing with now.

* **PowerBoots (2008):** Early attempt to integrate WPF with PowerShell.
* **WPK (2009):** Microsoft's attempt to standardize a UI-generation kit for administrative tool building.
* **[ShowUI](https://github.com/ShowUI/ShowUI) (2011-2014):** A combined evolution of PowerBoots and WPK.

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>

## Documentation

- [AutomationSmokeMode](./Docs/AutomationSmokeMode.md)
- [Autocomplete Guidance](./Docs/AutoComplete.md)
- [Design Philosophy](./Docs/DesignPhilosophy.md)
- [Theme and Style DSL Reference](./Docs/ThemeAndStyleDSL.md)
- [Chrome Adapter Proposal](./Docs/ChromeAdapterProposal.md)
- [Documenting This DSL](./Docs/DocumentingTheDSL.md)
- [Keyword Reference](./Docs/KeywordReference.md)
- [Contribution Checklist](./Docs/ContributionChecklist.md)
- [Keyword Entry Template](./Docs/Templates/KeywordEntryTemplate.md)
- [Maintainer Notes](./Docs/MaintainerNotes.md)
- [Release Readiness Checklist](./Docs/ReleaseReadinessChecklist.md)
- [Repository Migration Plan](./Docs/RepositoryMigrationPlan.md)
- [Development Log](./Docs/DevLog/2026-05.md)
- [RFC: Link Scriptblock Endpoints (Deferred)](./Docs/rfc/RFC-006-Link-Scriptblock-Endpoints.md)
- [Examples](./Examples)
- [DSL Development Resources](./Docs/DSLDevelopmentResources.md)

<div align="right"><sup><a href="#table-of-contents">(Jump to ToC)</a></sup></div>
