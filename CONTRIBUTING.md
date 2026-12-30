# Contributing to Nucleus

Nucleus is written in Swift 6 and SwiftUI. It depends on Sparkle, for updates, and bundles the official
`7zz` program of 7-Zip, for archives.

## Propose a change

The `main` branch is reserved for the maintainer: propose your changes in a pull request, merged once the tests pass. Start from
a fork or a new branch, then open the pull request against `main`.

## Build

```sh
Scripts/build-app.sh
open build/Nucleus.app
```

The first build downloads 7-Zip with `Scripts/fetch-7zip.sh`, which checks its SHA-256 checksum. To change its version, update both in
this script: [Decision 4](docs/DECISIONS/0004-bundle-7-zip.md).

The Command Line Tools are enough. Without Xcode, the script uses the macOS 26 SDK, because the 27 SDK requires SwiftUI macros
that only ship with Xcode.

By default, the signature is ad hoc: macOS forgets Full Disk Access at each rebuild. To keep it, create a local certificate
once, then sign with it:

```sh
Scripts/create-certificate.sh
CODESIGN_IDENTITY="Nucleus" Scripts/build-app.sh
```

`Scripts/install.sh` builds the application and copies it to `/Applications`. `Scripts/build-dmg.sh` creates the disk image
`build/Nucleus.dmg`.

## Test

```sh
Scripts/fetch-7zip.sh
swift test
Scripts/check-localization.sh
```

The tests that read or create real archives are skipped when 7-Zip has not been fetched.

Without Xcode, or when `xcode-select -p` points to the Command Line Tools, add
`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` before `swift test`.

`NucleusCoreTests` covers detection, safety and deletion. `NucleusTests` displays the pages of the application in memory, with
temporary folders and fake commands, and checks the navigation, the models, the settings and the accessibility of each page. Both
use the fakes of `TestSupport`.

`swift run nucleus-cli help` lists the terminal commands. `clean`, `uninstall`, `duplicates`, `stop`, `hosts`,
`sanitize`, `extract` and `compress` act on your Mac: add `--dry-run` while testing.

## Organization

| Folder | Contents |
| --- | --- |
| `Nucleus/Core` | Detection, safety, deletion and Homebrew, without any interface |
| `Nucleus/App` | Application state, sections, settings, notifications and updates |
| `Nucleus/UI` | SwiftUI views |
| `Nucleus/Resources` | Icon, permissions and texts in each language |
| `NucleusCLI` | `nucleus` command, shipped in the application as `nucleus-cli` |
| `NucleusFinder` | Button in the Finder toolbar, an extension that only calls the Finder services of Nucleus |
| `Tests` | Tests of `Nucleus/Core` (`NucleusCoreTests`) and of the application (`NucleusTests`), with their shared fakes (`TestSupport`) |
| `ReleaseNotes` | What is new in each version, in each language |
| `docs` | [Architecture](docs/ARCHITECTURE.md), [interface guidelines](docs/UX_GUIDELINES.md), [threat model](docs/THREAT_MODEL.md) and [decisions](docs/DECISIONS) |
| `docs/images` | Pictures of the READMEs, in each language, light and dark |
| `Scripts` | Build, translation check, publication and uninstallation |

`Core`, `UI` and `NucleusCoreTests` share the same subfolders, one per domain:

| Subfolder | Domain |
| --- | --- |
| `Applications` | Installed applications, leftover files, orphaned files, compatibility and associations |
| `Cleaning` | Caches, projects, large files, AI models, simulators, backups, Trash and history of deletions |
| `System` | Overview, diagnostic report, system load, startup items, processes, crashes, battery, extensions, fonts, Spotlight and keyboard cleaning |
| `Network` | Ports, connections and DNS |
| `Files` | Disk map, storage breakdown and history, duplicates, archives and metadata |
| `Developer` | Git repositories, containers, hosts file, environment, SSH keys and certificates |
| `Homebrew` | Packages, services, taps and profiles |
| `Security` | `SafetyGuard`, macOS protections, permissions, signatures, trust sheet and quarantine |

`Core/Support` and `UI/Components` contain what several domains use, `UI/DesignSystem` the colors and animations.

Reuse the shared components: `ItemRow` and `RowIcon` for list rows, `FilterTiles`, `StatTile` and `CardSection` for summaries,
`SegmentBar` for the parts of a whole, `HistoryChart` for a change over time, `FinderButton` to show a file, and `ScanModel` for a
read-only scan. It keeps its result when the page changes and shows its progress. Declare the model of a page in `PageModels`.

When a button is repeated in a list, name its row for VoiceOver with `accessibilityLabel(_:of:)`. A measurement that repeats uses
`taskWhileVisible`, so that it stops when its window is hidden.

A command that only reads writes its result through `Output`, as text and as JSON. A key or a value of this JSON never depends on
the language, except the texts meant to be read.

Every deletion must go through `SafetyGuard`, and every change to a system file through `ConfigurationService`, which keeps a copy
to undo it. A new detection rule must come with a test.

A command that only reads must set the `timeout` of its `Command`, and show an unknown state or an error if it does not answer. A
command that changes something has no time limit.

A task that can last more than a few seconds must show its progress. Pass a `WorkProgress` to the service, to
`Activity(title:progress:)` in the application and to `Terminal.tracking` in the command. Without a known total, the bar stays
indeterminate and only the count is shown.

Every action that changes something must be recorded in `ActivityLog`, with `AppState.track` in the application and
`Context.record` in the command. Pass the `LogOperation` to the service so that each line is written as it happens. The log is
separate from `OperationJournal`, which is only used to restore deletions.

Record an important technical choice in `docs/DECISIONS`, and update [ROADMAP.md](ROADMAP.md) when a step is done: it is the only
place that tracks progress.

Nucleus was called CleanBrew until version 1.1.1, and its identifier was `com.pollux.CleanBrew` until version 2.0.0.
`PreferencesMigration` takes over the settings of the old identifier, and `Scripts/publish.sh` announces it in the update feed:
without it, those versions would refuse any update. The `Application Support/CleanBrew` folder keeps the old name to preserve
the history.

## Translate

Texts are written in French in the code, and this French text is the translation key:

- `en.lproj/Localizable.strings` contains the English translation of each text, one per line.
- `Localizable.stringsdict`, in `en.lproj` and `fr.lproj`, contains the texts that change with a number.
- `fr.lproj/InfoPlist.strings` contains the French permission requests, written in English in `Info.plist`.
- `ServicesMenu.strings`, in `en.lproj` and `fr.lproj`, contains the names of the Finder services declared in `Info.plist`.

`Scripts/build-app.sh` generates the French `Localizable.strings` file. A Mac set to another language gets English.

`Scripts/check-localization.sh` compares these files with the texts of the code. It fails if a translation is missing, no longer
used, or does not have the same variables.

## Publish a version

Reserved for the maintainer. Prepare the certificate with `Scripts/create-certificate.sh` and the update signing key with
`Scripts/setup-updates.sh`, only once. An Apple Development certificate is not suitable: it contains an email address, which
would become public.

Keep a copy of the private key outside this Mac and never add it to the repository: without it, installed versions refuse any
update.

To publish, describe what is new in `ReleaseNotes/en/<version>.md` and `ReleaseNotes/fr/<version>.md`, for example
`ReleaseNotes/en/1.3.0.md`. The version number of the application comes from the name of this file. Both files have the same
content, grouped by theme: `##` headings, then one `-` item per change that says what it does for the user and where to find it.
Fixes come last.

Before publishing, update the READMEs and their pictures when a feature or a screen changes. The pictures only show fictional
applications and files. Push your commits to `main`, then run from your Mac:

```sh
CODESIGN_IDENTITY="Nucleus" Scripts/publish.sh
```

The script checks the translations, runs the tests and stops if anything fails. It then builds and signs the application,
creates its disk image and publishes the release. Users then receive the update, with the release notes in their language.
GitHub Actions only runs the tests, the translation check and a build on pull requests, without any signing key.
