# 4. Bundle 7-Zip to read and create archives

**Status:** accepted

## Context

macOS can read ZIP and tar archives, but cannot open encrypted 7z or RAR files, split archives or ZIP files protected with AES. Asking
the user to install a tool from Homebrew would make a daily feature depend on something most people do not have. Writing parsers for
these formats would add a lot of code that reads untrusted files.

## Decision

- Bundle the official `7zz` program in `Contents/Helpers`, unchanged. `Scripts/fetch-7zip.sh` downloads a fixed version from the
  7-Zip repository and refuses it if its SHA-256 checksum differs. It is signed again with the certificate of Nucleus.
- Use `bsdtar`, from macOS, for tar archives and for ZIP files made by Finder, because it restores links, permissions and extended
  attributes.
- Run both with `sandbox-exec`: everything is denied except reading the archive or the chosen files, listing the folder that
  contains those files and writing in a temporary folder. Network access and new processes are denied.
- Send passwords through standard input, never in the arguments, which other processes can read.
- Extract into a temporary folder on the same disk, check the result, then move it under a name that does not exist yet.
- Do not create RAR archives: the compression is proprietary, and the license of the RAR code in 7-Zip only allows reading them.

## Consequences

- 7-Zip adds about 3 MB to the application. It is under the LGPL, with a restriction on the RAR code, and its license ships in the
  application.
- A vulnerability in 7-Zip concerns Nucleus: update the version and the checksum in `Scripts/fetch-7zip.sh`, then publish. The
  sandbox limits what such a vulnerability can reach.
- Apple marks `sandbox-exec` as deprecated, although macOS still uses its rules. If it disappears, archives stop opening instead of
  being read without protection.
- The first build needs the network. The archive tests are skipped when `7zz` has not been fetched, so the publication script and
  the pull request checks fetch it first.
