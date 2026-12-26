# Contributing to Nucleus

Nucleus is written in Swift 6 and SwiftUI. Its only dependency is Sparkle, for updates.

## Propose a change

The `main` branch is reserved for the maintainer: propose your changes in a pull request, merged once the tests pass. Start from
a fork or a new branch, then open the pull request against `main`.

## Build

```sh
Scripts/build-app.sh
open build/Nucleus.app
```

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
swift test
Scripts/check-localization.sh
```

Without Xcode, add `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` before `swift test`.

`swift run nucleus-cli help` lists the terminal commands. Only `clean` and `uninstall` delete files: add `--dry-run` while
testing.

## Organization

| Folder | Contents |
| --- | --- |
| `Nucleus/Core` | Detection, safety, deletion and Homebrew, without any interface |
| `Nucleus/App` | Application state, notifications and updates |
| `Nucleus/UI` | SwiftUI views |
| `Nucleus/Resources` | Icon, permissions and texts in each language |
| `NucleusCLI` | `nucleus` command, shipped in the application as `nucleus-cli` |
| `Tests` | Tests of `Nucleus/Core` |

Every deletion must go through `SafetyGuard`. A new detection rule must come with a test.

Nucleus was called CleanBrew until version 1.1.1, and its identifier was `com.pollux.CleanBrew` until version 2.0.0.
`PreferencesMigration` takes over the settings of the old identifier, and `Scripts/publish.sh` announces it in the update feed:
without it, those versions would refuse any update. The `Application Support/CleanBrew` folder keeps the old name to preserve
the history.

## Translate

Texts are written in French in the code, and this French text is the translation key:

- `en.lproj/Localizable.strings` contains the English translation of each text, one per line.
- `Localizable.stringsdict`, in `en.lproj` and `fr.lproj`, contains the texts that change with a number.
- `fr.lproj/InfoPlist.strings` contains the French permission requests, written in English in `Info.plist`.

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
`ReleaseNotes/en/1.3.0.md`. The version number of the application comes from the name of this file. Push your commits to
`main`, then run from your Mac:

```sh
CODESIGN_IDENTITY="Nucleus" Scripts/publish.sh
```

The script checks the translations, runs the tests and stops if anything fails. It then builds and signs the application,
creates its disk image and publishes the release. Users then receive the update, with the release notes in their language.
GitHub Actions only runs the tests, the translation check and a build on pull requests, without any signing key.
