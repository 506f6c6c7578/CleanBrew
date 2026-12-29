# Threat model

This document lists what Nucleus protects, against whom, and what it cannot prevent. It covers the application and the `nucleus`
command. Report a vulnerability as described in [SECURITY.md](../SECURITY.md).

## Assets

- The files of the user, and the ability to restore them.
- The integrity of macOS and of its settings.
- Administrator rights and the permissions given to Nucleus, Full Disk Access above all.
- Secrets that Nucleus may come across: private keys, tokens, environment variables.
- The update channel.

## Trust boundaries

| Source | Trust |
| --- | --- |
| Tools of macOS in `/usr/bin`, `/usr/sbin` and `/System` | Trusted, but may fail, hang or change their output |
| Homebrew, Docker and Podman | Installed by the user, run with separate arguments |
| File names, `Info.plist` files, launch agents, `Brewfile`, Git repositories | Not trusted |
| Shell profiles of the user | Run by their own shell to read the `PATH`, as a terminal does. A line is only changed if its form is recognized |
| Update feed and disk image | Not trusted until their signature is checked |

## Threats and mitigations

| Threat | Mitigation | What remains |
| --- | --- | --- |
| A symbolic link or a crafted name leads to another folder | Paths are normalized and must stay in the allowed locations | None known |
| A file is replaced between the scan and the action | The file is compared again right before the action | A very short window remains between this check and the action of macOS |
| A file shared by several applications is deleted | Shared files are locked or hidden, and uncertain ones are not selected | An application can use a file without declaring it anywhere. The Trash allows a restore |
| A path or a name injects a command | Arguments are passed separately. Administrator commands quote each argument, and tests cover special characters | None known |
| A Git repository runs its own commands | Git is run with options that disable them, and such a repository is skipped | Depends on the options that Git offers |
| A `Brewfile` contains code | Only simple package declarations are accepted | The packages themselves are trusted by the user |
| A command hangs or floods its output | Read commands have a time limit, and captured output is capped | Homebrew and cleaning commands have no time limit, but can be followed or cancelled |
| A container name, a domain or a file sent by Finder is crafted | Containers are read by their hexadecimal identifier, a domain must have a strict form, and files from Finder go through the same checks as in the window. Container output is capped | None known |
| A crafted PDF is given to **Metadata** | It is read from a private copy, with limits on depth and decompressed size. Anything unexpected is refused, and the result is checked before it is kept | ImageIO and Core Graphics, from macOS, also read the file |
| Metadata remains in a cleaned copy | Only the objects used by the document are written. The copy is examined again and dropped if anything is found | Visible text, attachments and photos other than JPEG inside a PDF are not cleaned |
| A secret reaches the log or an export | Known formats are masked before writing, and in the messages of containers. The diagnostic report only contains states and titles | An unknown format may not be recognized: read an export before sharing it |
| Private keys are exposed | Only the type, size and fingerprint are shown | None known |
| Another process uses the permissions of Nucleus | Hardened runtime, and no service left running in the background with administrator rights | Library validation is disabled so that Sparkle can load without a Developer ID |
| A modified update is installed | Sparkle checks the signature before opening the archive | Losing the private signing key would compromise updates |
| Keyboard cleaning is used to spy | Received keys are neither kept nor written | None known |

## Not covered

- A Mac that is already compromised, or an attacker with administrator rights.
- Malicious behavior of a correctly signed application: Nucleus describes its publisher and origin, not what it does.
- What macOS does not let an application observe.

"None known" is not a guarantee.
