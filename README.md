<div align="center">

<img src="docs/images/icon.png" width="128" alt="Nucleus icon">

# Nucleus

**Cleanly uninstall your applications, free up space, manage Homebrew and keep an eye on your Mac.**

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
why each file is listed and lets you decide. It also brings disk maintenance, system monitoring, Homebrew, development tools
and permission checks together in a single native application.

## Features

Nucleus opens on an **Overview**: the available space, the active protections, the updates, the latest operations and what
deserves your attention, with a link to the right page. It shows facts, without giving a grade, says what it could not check and
does not change anything. You can ignore a finding: it comes back if it gets worse or involves a new item. **Diagnostics...** prepares an anonymous report to attach to a help request.

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/overview-dark.png">
  <img src="docs/images/en/overview-light.png" width="860" alt="Overview: available space, active protections, recent activity and what to review">
</picture>

</div>

### Applications

| Section | What it does |
| --- | --- |
| **Uninstaller** | Removes an application and its leftover files, ranked by confidence level |
| **Orphaned Files** | Finds what applications you already deleted have left behind |
| **Compatibility** | Finds software built for Intel Macs, which macOS 28 will barely support anymore |
| **Associations** | Chooses which application opens each file type and repairs the "Open With" menu |

### Storage

| Section | What it does |
| --- | --- |
| **Disk Space** | Shows how your disk is used and what can be recreated. Cleans the caches of applications, Xcode, npm, pnpm, pip, Cargo, Go or Gradle, those of Docker and Podman, and your project dependencies. Also finds large files, Node and Python versions installed by nvm and pyenv, Hugging Face, LM Studio and Ollama AI models, and Xcode simulators. Then compares the estimate with the space really freed, and can keep a daily reading of the available space |
| **Disk Map** | Draws what takes up space in a folder or on the whole disk. Click a folder to open it |
| **Duplicates** | Finds identical files, whatever their names, and always keeps one copy |
| **Archives** | Opens, browses, checks and extracts ZIP, 7z, RAR, tar and many other archives, without ever replacing a file. Creates ZIP, 7z and tar archives, with a password or in several parts |
| **Backups** | Deletes Time Machine snapshots, excludes from your backups the folders that can be recreated and shows the space taken by iPhone and iPad backups |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/map-dark.png">
  <img src="docs/images/en/map-light.png" width="860" alt="Disk map: the size of each folder, drawn as rectangles">
</picture>

</div>

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/storage-dark.png">
  <img src="docs/images/en/storage-light.png" width="860" alt="Disk space: how the disk is used and what can be recreated">
</picture>

</div>

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/archives-dark.png">
  <img src="docs/images/en/archives-light.png" width="860" alt="Archives: the contents of a ZIP file, with a warning about the program it contains">
</picture>

</div>

### System and Startup

| Section | What it does |
| --- | --- |
| **Startup Items** | Shows who published what launches in the background, reports additions and lets you disable them. Explains when each one runs and lets you change your own agents |
| **Active Processes** | Shows what uses the processor, memory and disk, and lets you stop a program |
| **Crashes** | Shows which applications crashed, when and why |
| **Network** | Shows which program is using a port, lets you stop it, lists the servers your applications are connected to and tests your DNS servers |
| **Battery and Sleep** | Shows battery wear, cycles and temperature, and which applications keep your Mac from sleeping |
| **Extensions and Fonts** | Lists the modules added to Finder, Safari, Quick Look or the system, and the fonts you have added, including duplicates |
| **Spotlight** | Shows whether your disks are indexed and rebuilds the index when search misses files |
| **Keyboard Cleaning** | Blocks the keyboard, trackpad and mouse and turns the screens black while you clean your Mac |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/network-dark.png">
  <img src="docs/images/en/network-light.png" width="860" alt="Programs using a port, with a button to stop them">
</picture>

</div>

### Homebrew

| Section | What it does |
| --- | --- |
| **Packages and Casks** | Installs, updates and uninstalls, without the command line. Can look for new versions every day or every week |
| **Dependencies** | Shows why a package is installed and what needs it |
| **Services and Taps** | Starts and stops services, adds and removes third-party taps |
| **Profiles** | Exports and imports a `Brewfile` to get your software back on another Mac |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/dependencies-dark.png">
  <img src="docs/images/en/dependencies-light.png" width="860" alt="Homebrew packages that depend on openssl">
</picture>

</div>

### Development

| Section | What it does |
| --- | --- |
| **Git Repositories** | Points out the changes and commits that only exist on this Mac |
| **Containers** | Shows the state of your Docker and Podman containers and their latest messages, without changing anything |
| **Environment** | Checks the `PATH` of your terminal, shows which file defines each variable and removes missing or duplicate folders |
| **Hosts File** | Turns lines of `/etc/hosts` on or off, one by one or by profile |
| **Keys and Certificates** | Lists your SSH keys and the certificates about to expire |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/environment-dark.png">
  <img src="docs/images/en/environment-light.png" width="860" alt="PATH folders, with those that are missing or duplicated">
</picture>

</div>

### Security and Audit

| Section | What it does |
| --- | --- |
| **Mac Protection** | Checks FileVault, SIP, Gatekeeper, the firewall, updates and the other macOS protections, with a link to the setting and to the explanation from Apple |
| **Privacy** | Shows which applications can access the disk, the screen or the keyboard |
| **Signatures** | Identifies the developer of each application, checks that its files have not been modified and brings together its signature, origin and permissions in one sheet |
| **Metadata** | Makes copies of your photos and PDFs without GPS location, device, author, title or dates, before you share them. For videos, sounds and text files, only removes the attributes added by macOS |
| **History and Quarantine** | Restores what Nucleus moved to the Trash, undoes its system changes, keeps a complete log of its operations and shows where downloaded files came from |

### Every day

With `⌘K`, you find a section, an application or a package. The arrows next to the title go back to previous pages. With `⌘?`,
the help presents each feature. Lists with checkboxes can be searched and filtered. During a long scan, a progress bar shows how
far it has got. If it finishes while you are on another page, a notification takes you back to it in one click.

The menu bar shows the available space, the processor, the memory and the findings to review. Nucleus offers a cleanup there when
you delete an application in Finder. It can also repeat the Overview every day or every week and only notify you of a new finding,
or remind you, once a week at most, of inactive projects whose dependencies take up space. If you turn it on, it also looks for
Homebrew updates and tells you which packages are concerned, without installing any. It never deletes anything by itself.

In Finder, a right click on an application offers to uninstall it with Nucleus, and on a photo, a video, a PDF or a text file, to
remove its metadata. On any file, it offers to compress it, and on an archive, to extract it. A button in the Finder toolbar, to turn
on in the settings, brings the actions for the selected files together.

Nucleus is available in English and French, and follows the language and the theme of your Mac. In the settings, you can choose
others, hide the sections you do not use and decide whether Nucleus opens minimized when the Mac starts.

### In the terminal

Install the `nucleus` command from **Settings > Terminal**. Nucleus adds a link in a folder where the terminal already looks
for its commands, without touching your configuration.

```sh
nucleus check
nucleus status
nucleus trust "Application name"
nucleus report
nucleus containers
nucleus dns example.com
nucleus clean --dry-run
nucleus uninstall "Application name"
nucleus duplicates ~/Downloads --dry-run
nucleus archive photos.zip
nucleus extract photos.zip
nucleus compress photos.7z Photos --password
nucleus hosts
nucleus log
```

It follows the exclusions and the simulation mode of the application, and asks for confirmation before deleting or changing
anything. In a script, you have to add `--dry-run` or `--yes`, and `--json` gives the result of a scan in a format that a program
can read. The other commands are in the **Help** section and in `nucleus help`.

macOS grants Full Disk Access to each application separately: the one given to Nucleus does not extend to your terminal. The
command works without it, but its scans may be incomplete. Granting it to the terminal also gives it to everything you run
there.

## Installation

Nucleus requires macOS 14 or later and an Apple Silicon Mac.

1. Download the `.dmg` file of the [latest version](https://github.com/506f6c6c7578/Nucleus/releases/latest).
2. Open it, then drag **Nucleus** onto the **Applications** folder.
3. Open Nucleus. macOS blocks this first launch, because the application is not notarized by Apple.
4. Go to **System Settings > Privacy & Security**, then click **Open Anyway**.

Homebrew, Docker and Podman are optional. Without them, only their features are unavailable.

### Permissions

They are all optional.

| Permission | Purpose |
| --- | --- |
| Full Disk Access | Clean application containers, read the permissions you have granted and iPhone and iPad backups |
| Accessibility | Block the keyboard, trackpad and mouse during **Keyboard Cleaning** |
| Automation | Let Homebrew quit an application while uninstalling it |
| Notifications | Report an application deleted from Finder, a new finding of the Overview, inactive projects, Homebrew packages to update or a Nucleus update |
| Desktop, Documents, Downloads | Look for large files, duplicates, Git repositories and your project dependencies there |

The administrator password is only requested for the actions that need it, such as rebuilding the Spotlight index, changing
the hosts file or measuring the folders reserved for the administrator in the disk map.

## Safety

Nucleus deletes files: caution comes before completeness.

**Before a deletion**

- Nothing is deleted without your confirmation, and a simulation mode shows the result without changing anything.
- Each path is checked twice, during the scan, then right before the action.
- A file used by another application is locked or hidden.
- The cleanup of development tools is limited to a fixed list of caches.
- In your projects, only `node_modules`, `.venv`, `target` and `.build` can be listed, never selected in advance. There must
  be a lockfile to recreate them, and Git must not track them.
- Large files, fonts, duplicates and AI models are never selected in advance. The fonts of macOS are not listed.
- In a group of duplicates, one copy is always locked. Nucleus checks that it is intact right before deleting the others.
- Ollama models share their files: Nucleus does not delete them and gives the command to use.
- iPhone and iPad backups are shown, never deleted.
- An item that is selected, then hidden by a search or a filter, is kept.
- A Node or Python version that is in use, is the default or contains pyenv environments is locked.

**During a deletion**

- Your files go to the Trash and can be restored until it is emptied.
- Homebrew, Docker and Podman permanently delete what you ask them to clean up. Volumes are shown, never deleted.
- Simulators and Time Machine snapshots are also permanently deleted, after a warning. An open simulator is protected.

**When a system file changes**

- Only the hosts file, your own launch agents and the `PATH` lines in your terminal files can be changed. Nucleus keeps a copy
  before each change, and you can undo it from the history.
- A `PATH` line is only deleted if all it does is add a missing or duplicate folder. Nucleus then runs your shell again, and puts
  the file back if the rest of the `PATH` has changed.
- If the file changed in the meantime, Nucleus stops without writing anything.

**The rest of the time**

- The protections of macOS, permissions, signatures, quarantine, connections, crash reports, SSH keys and certificates are read,
  never changed. The content of a private key is never displayed.
- An ignored finding stays visible in its own list. An ignored protection is never counted as active.
- Containers and their messages are read, never changed. Recognized passwords and tokens are hidden in them.
- Git repositories are read without contacting any server. A repository that runs its own commands is not scanned.
- Excluding a folder from backups only adds a mark that Time Machine can read. You can remove it in the same place.
- An archive is read by an isolated tool, without network access, that only writes in a temporary folder. Links that lead outside are
  not extracted, nothing is replaced, and Nucleus stops before filling the disk. The files keep the quarantine mark of the archive.
- Passwords of archives stay in memory until the archive is closed. They are neither saved nor written to the log.
- Metadata is removed from a copy: the original stays intact. Programs, archives and installers are refused, so that this tool
  cannot be used to bypass the checks of macOS. The copy of a PDF is read again before it is kept. A PDF that is signed,
  encrypted or whose structure is not recognized is refused.
- A process that belongs to macOS or to another user cannot be stopped from Nucleus.
- **Keyboard Cleaning** blocks the keys without recording them. Holding `⌘` and `esc` for 3 seconds ends it. It also ends by
  itself after the time you choose, when your Mac is locked or when a password is requested. Touch ID and the power button
  cannot be blocked.
- A `Brewfile` can contain code. Nucleus rejects any line that is not a simple package declaration.
- Updates are signed. A modified version is rejected before it is even opened.
- The log stays on your Mac, readable only by you, and is removed after 90 days. Recognized passwords and tokens are hidden in
  it. When exported, your home folder is replaced with `~`.
- The diagnostic report contains no application, file, disk or certificate name. You read it in full before saving it, and
  Nucleus does not send it.
- The readings of the available space are off by default. They stay on your Mac, for one year at most, and are deleted when you
  turn them off.
- A macOS tool that does not answer is stopped after a delay, and what it should have checked is shown as unknown.
- No data is collected. Nucleus only contacts GitHub, to look for its updates. If you turn on the display of domains or run a
  test in **Network**, it also queries your DNS servers. Homebrew uses its own connection, when you run it or for the automatic
  check you have chosen.

[SECURITY.md](SECURITY.md) explains how to report a vulnerability, and the [threat model](docs/THREAT_MODEL.md) what Nucleus
cannot prevent.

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
[CONTRIBUTING.md](CONTRIBUTING.md), and what comes next in the [roadmap](ROADMAP.md).

## License

Nucleus is distributed under the [MIT license](LICENSE). Updates use [Sparkle](https://sparkle-project.org) and
archives [7-Zip](https://www.7-zip.org), under the LGPL with a restriction on the RAR code. Their licenses are included in the
application. Nucleus is not affiliated with Homebrew, Docker, Podman or Apple.
