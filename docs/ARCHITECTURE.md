# Architecture

Nucleus is a Swift package with six targets. The rules for contributors are in [CONTRIBUTING.md](../CONTRIBUTING.md).

| Target | Role | Depends on |
| --- | --- | --- |
| `NucleusCore` | Detection, safety, deletion, measurements and Homebrew, without any interface | Nothing |
| `Nucleus` | SwiftUI application | `NucleusCore`, Sparkle |
| `NucleusCLI` | `nucleus` command | `NucleusCore` |
| `NucleusCoreTests` | Tests of `NucleusCore`, in temporary folders and with fake commands | `NucleusCore`, `TestSupport` |
| `NucleusTests` | Tests of the application: navigation, models, settings and accessibility | `Nucleus`, `TestSupport` |
| `TestSupport` | Fake commands, Trash and folders shared by the tests | `NucleusCore` |

The application and the command share the same rules because both only call `NucleusCore`.

## Flow of a scan

1. A view starts a scan through `ScanModel` or `CleanupModel`. Both live in the environment, so changing page stops nothing.
2. The model calls a service of `NucleusCore`, outside the main thread, with a `WorkProgress`.
3. The service reads the disk or runs a command through `CommandRunning`. Every read command has a time limit.
4. The result, partial or not, comes back to the view. A command that does not answer gives an error or an unknown state, never a safe one.

## Flow of a deletion

| Step | Where |
| --- | --- |
| Discover | A scanner lists the files and the evidence that links them to an application or a cache |
| Check | `SafetyGuard.cleanableFile` accepts or refuses the path |
| Preview | The view shows the path, the size and the reason. Uncertain files are not selected |
| Confirm | A dialog says whether the result can be undone |
| Check again | `SafetyGuard.validate` compares the file with the one that was scanned |
| Execute | `SafeCleanerService` moves the files to the Trash |
| Record | `ActivityLog` writes what was removed, refused or missing. `OperationJournal` keeps what is needed to restore |

## Ignored findings

`ReviewMemory` keeps what the user chose to ignore: a stable key, the severity and the identifiers of the items, never a displayed
text. A finding comes back when it is more severe or has a new item. `SettingsStore` holds the only copy, so the Overview, Mac
Protection, the menu bar and the `nucleus` command always agree. The diagnostic report keeps every finding.

The pages that list everything, such as Signatures or Crashes, are not filtered: ignoring a finding silences a reminder, it does not
hide a fact.

## Entry points outside the window

| Entry | What it can do |
| --- | --- |
| Finder services (`ServiceProvider`) | Open the uninstaller or the metadata page with the chosen files. Nothing starts without a confirmation |
| Menu bar | Show measurements while it is open, open a page or run the Overview |
| `PeriodicTask` | Run the Overview or look for inactive projects, read-only, then send a notification |
| First launch after an update | Open the release notes once, without taking the focus |

## Operations

### Read-only

Overview, disk map and storage breakdown, compatibility, crashes, connections, DNS test, containers and their messages, battery, fonts of macOS, dependencies, Git
repositories, SSH keys and certificates, macOS protections, permissions, signatures, trust sheet, quarantine and diagnostic report.

### Changing something

In simulation mode, each of these actions is either simulated or turned off.

| Action | Service | Way back |
| --- | --- | --- |
| Uninstall, clean caches and projects, delete orphans, duplicates, large files, fonts or AI models | `UninstallService`, `SafeCleanerService` | Restore from the history until the Trash is emptied |
| Uninstall or update a package, clean the Homebrew cache | `HomebrewService` | None, reinstall |
| Clean Docker and Podman | `ContainerService` | None. Volumes are never deleted |
| Delete a simulator | `SimulatorService` | None |
| Delete a Time Machine snapshot | `TimeMachineSnapshotService` | None |
| Change `/etc/hosts`, a launch agent or a `PATH` line | `ConfigurationService`, `PathRepairService` | Undo from the history |
| Turn a startup item or an extension on or off | `LaunchItemService`, `ExtensionService` | Same switch |
| Exclude a folder from backups | `BackupExclusionService` | Same switch |
| Choose the application that opens a file type | `FileAssociationService` | Same menu |
| Rebuild the "Open With" menu or the Spotlight index | `FileAssociationService`, `SpotlightService` | Not needed, macOS recreates them |
| Stop a process | `ProcessStopService`, `PortReleaseService` | None, reopen it |
| Make copies without metadata | `MetadataCleaner` | Delete the copies, the original is untouched |

Two actions concern Nucleus itself or its own session: installing the `nucleus` command and blocking the keyboard
(`InputBlocker`), which always has a time limit.

## Data kept on the Mac

Everything is in `~/Library/Application Support/CleanBrew`, the former name of the application, except the settings.

| Data | Kept |
| --- | --- |
| Operation log | 90 days, readable only by the user, secrets masked |
| Deletions that can be restored | The latest 5,000 |
| Copies of changed system files | The latest 200 |
| Battery history | One sample per day |
| Ignored findings and findings already seen | In the settings, until they are removed or replaced by the next review |
| Available space history | One sample per day, for up to 365 days, only if it is turned on. Turning it off deletes it |

## Permissions

Each permission is optional and only removes the features that need it. The list is in the [README](../README.md#permissions).
