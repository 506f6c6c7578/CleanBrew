<div align="center">

<img src="docs/images/icon.png" width="128" alt="Nucleus icon">

# Nucleus

**Cleanly uninstall your applications, free up space, manage Homebrew and check your Mac's security.**

[![Latest version](https://img.shields.io/github/v/release/506f6c6c7578/Nucleus?label=version&color=6d28d9)](https://github.com/506f6c6c7578/Nucleus/releases/latest)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-555?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-f05138?logo=swift&logoColor=white)
[![MIT License](https://img.shields.io/badge/license-MIT-3a7bd5)](LICENSE)

[Français](README.fr.md) · [Website](https://nucleus.paulviandier.com/en/) · [Download](https://github.com/506f6c6c7578/Nucleus/releases/latest) · [Features](#features) · [Safety](#safety) · [Contribute](CONTRIBUTING.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/uninstall-dark.png">
  <img src="docs/images/en/uninstall-light.png" width="860" alt="Uninstalling an application, with the list of its leftover files">
</picture>

<sub>Demo applications and files.</sub>

</div>

Moving an application to the Trash often leaves caches, settings and startup programs behind. Nucleus finds them, explains
why each file is listed and lets you decide. It also brings disk maintenance, Homebrew and permission checks together in a
single native application.

## Features

### Applications

| Section | What it does |
| --- | --- |
| **Uninstaller** | Removes an application and its leftover files, ranked by confidence level |
| **Orphaned Files** | Finds what applications you already deleted have left behind |
| **Associations** | Chooses which application opens each file type and repairs the "Open With" menu |

### System and Startup

| Section | What it does |
| --- | --- |
| **Startup Items** | Shows who published what launches in the background, reports additions and lets you disable them |
| **Extensions and Fonts** | Lists the modules added to Finder, Safari, Quick Look or the system, and the fonts you have added, including duplicates |
| **Disk Space** | Cleans the caches of applications, Xcode, npm, pnpm, pip, Cargo, Go or Gradle, those of Docker and your project dependencies. Also finds large files, Xcode simulators and Time Machine snapshots |
| **Network** | Shows which program is using a port, lets you stop it and lists the servers your applications are connected to |
| **Spotlight** | Shows whether your disks are indexed and rebuilds the index when search misses files |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/storage-dark.png">
  <img src="docs/images/en/storage-light.png" width="860" alt="Development tool caches and space used by Docker">
</picture>

</div>

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/network-dark.png">
  <img src="docs/images/en/network-light.png" width="860" alt="Programs using a port, with a button to stop them">
</picture>

</div>

### Homebrew

| Section | What it does |
| --- | --- |
| **Packages and Casks** | Installs, updates and uninstalls, without the command line |
| **Dependencies** | Shows why a package is installed and what needs it |
| **Services and Taps** | Starts and stops services, adds and removes third-party taps |
| **Profiles** | Exports and imports a `Brewfile` to get your software back on another Mac |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/dependencies-dark.png">
  <img src="docs/images/en/dependencies-light.png" width="860" alt="Homebrew packages that depend on openssl">
</picture>

</div>

### Security and Audit

| Section | What it does |
| --- | --- |
| **Privacy** | Shows which applications can access the disk, the screen or the keyboard |
| **Signatures** | Identifies the developer of each application and checks that its files have not been modified |
| **History and Quarantine** | Restores what Nucleus moved to the Trash and shows where downloaded files came from |

With `⌘K`, you find a section, an application or a package. With `⌘?`, the help presents each feature. From the menu bar,
Nucleus offers a cleanup when you delete an application in Finder. It can also remind you, once a week at most, of inactive
projects whose dependencies take up space.

Nucleus is available in English and French. It follows the language of your Mac, or the one you choose in
**Settings > Language**.

### In the terminal

Install the `nucleus` command from **Settings > Terminal**. Nucleus adds a link in a folder where the terminal already looks
for its commands, without touching your configuration.

```sh
nucleus status
nucleus clean --dry-run
nucleus uninstall "Application name"
```

It follows the exclusions and the simulation mode of the application, and asks for confirmation before deleting. In a script,
you have to add `--dry-run` or `--yes`. The other commands are in the **Help** section and in `nucleus help`.

macOS grants Full Disk Access to each application separately: the one given to Nucleus does not extend to your terminal. The
command works without it, but its scans may be incomplete. Granting it to the terminal also gives it to everything you run there.

## Installation

Nucleus requires macOS 14 or later and an Apple Silicon Mac.

1. Download the `.dmg` file of the [latest version](https://github.com/506f6c6c7578/Nucleus/releases/latest).
2. Open it, then drag **Nucleus** onto the **Applications** folder.
3. Open Nucleus. macOS blocks this first launch, because the application is not notarized by Apple.
4. Go to **System Settings > Privacy & Security**, then click **Open Anyway**.

Homebrew and Docker are optional. Without them, only their features are unavailable.

### Permissions

They are all optional.

| Permission | Purpose |
| --- | --- |
| Full Disk Access | Clean application containers and read the permissions you have granted |
| Automation | Let Homebrew quit an application while uninstalling it |
| Notifications | Report an application deleted from Finder, inactive projects or a Nucleus update |
| Desktop, Documents, Downloads | Look for large files and your project dependencies there |

The administrator password is only requested for the actions that need it, such as rebuilding the Spotlight index.

## Safety

Nucleus deletes files: caution comes before completeness.

**Before a deletion**

- Nothing is deleted without your confirmation, and a simulation mode shows the result without changing anything.
- Each path is checked twice, during the scan, then right before the action.
- A file used by another application is locked or hidden.
- The cleanup of development tools is limited to a fixed list of caches.
- In your projects, only `node_modules`, `.venv`, `target` and `.build` can be listed, never selected in advance. There must
  be a lockfile to recreate them, and Git must not track them.
- Large files and fonts are never selected in advance. The fonts of macOS are not listed.

**During a deletion**

- Your files go to the Trash and can be restored until it is emptied.
- Homebrew and Docker permanently delete what you ask them to clean up. Docker volumes are shown, never deleted.
- Simulators and Time Machine snapshots are also permanently deleted, after a warning. An open simulator is protected.

**The rest of the time**

- Permissions, signatures, quarantine and connections are read, never changed.
- A process that belongs to macOS or to another user cannot be stopped from Nucleus.
- A `Brewfile` can contain code. Nucleus rejects any line that is not a simple package declaration.
- Updates are signed. A modified version is rejected before it is even opened.
- No data is collected. Nucleus only contacts GitHub, to look for its updates. If you turn on the display of domains in
  **Network**, it also queries your DNS server.

### How a file is recognized

| Confidence | Evidence | By default |
| --- | --- | --- |
| 100% | Exact identifier, embedded component, signed group, launched program, path declared by Homebrew | Selected |
| 70% | Exact name of the application, component shared by the developer's apps | Selected |
| 40% | Folder or identifier from the same developer | Not selected |

An orphaned file is never selected in advance.

## Uninstall Nucleus

Turn off **Open Nucleus at login** in Settings, quit the application, then move it to the Trash. From a copy of the
repository, `Scripts/uninstall.sh` also removes its history, settings, permissions and the `nucleus` command.

## Contribute

Ideas, bug reports and contributions are welcome in the
[issues](https://github.com/506f6c6c7578/Nucleus/issues). Building, testing and publishing are described in
[CONTRIBUTING.md](CONTRIBUTING.md).

## License

Nucleus is distributed under the [MIT license](LICENSE). Updates use [Sparkle](https://sparkle-project.org), whose license is
included in the application. Nucleus is not affiliated with Homebrew, Docker or Apple.
