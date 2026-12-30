# Security

Nucleus deletes files, stops processes and reads the security settings of a Mac. This page explains how to report a
vulnerability and what Nucleus promises.

## Report a vulnerability

Do not describe the vulnerability in a public issue. Use **Report a vulnerability** in the
[Security tab](https://github.com/506f6c6c7578/Nucleus/security) of the repository. If the button is missing, open an issue that
only asks for a private way to contact the maintainer, without any detail.

Please include the version of Nucleus and macOS, the steps to reproduce, and what an attacker could obtain. The **Diagnostics...**
button of the Overview, or `nucleus report`, prepares a summary without any application, file, disk or certificate name. Read it
before you attach it.

Only the latest version receives fixes.

## What matters most

- Deleting or changing a file outside the allowed locations, for example with a symbolic link or a path that changed after the scan.
- Writing outside the chosen folder, or losing the quarantine mark, when an archive is extracted.
- Running a command from a path, a file name, a `Brewfile`, a Git repository or a shell profile.
- Obtaining administrator rights through Nucleus.
- Installing an update that was not signed by the maintainer.
- Finding a secret, or a personal path, in an export, a copy or the log.

## What Nucleus guarantees

- Nothing is deleted without confirmation, and each path is checked again right before the action.
- External programs receive their arguments separately. When macOS requires a shell for an administrator command, each argument is
  quoted.
- The protections of macOS, permissions, signatures, quarantine marks and containers are read, never changed. Only the cleanup you
  confirm removes unused Docker and Podman data.
- Extracting or creating an archive never replaces a file. The tool that reads it is isolated and has no network access.
- No administrator right is kept in the background. macOS asks for the password for each action that needs it.
- No telemetry and no account. Nucleus contacts GitHub to look for updates and, if you turn on domain names or run a test in
  **Network**, your DNS servers. Homebrew, Docker and Podman use their own connections when you run them. If you turn on the
  scheduled check, Homebrew also looks for new versions every day or every week, without updating any package.

## What Nucleus does not do

- It is not an antivirus. A valid signature identifies a publisher, it does not prove that an application is safe.
- It does not see everything: macOS hides some permissions, and does not list every connection.
- It is not notarized by Apple yet. macOS therefore asks for a manual approval at the first launch.

The threats considered and their limits are in the [threat model](docs/THREAT_MODEL.md).
