# 5. Look for Homebrew updates on a schedule

**Status:** accepted

## Context

Nucleus runs every `brew` command with `HOMEBREW_NO_AUTO_UPDATE`, so that reading the packages never starts a download. The number of
updates therefore came from the last `brew update`, whatever its age: a Mac could show no update for months. Until now, scheduled tasks
only read the Mac, and `brew update` changes the files of Homebrew.

## Decision

- Add a setting to look for Homebrew updates every day or every week. It is turned off by default, because it uses the network.
- Only run `brew update`. It updates Homebrew itself, its taps and its list of versions. It never installs or updates a package:
  that can quit an application, ask for a password or break a project, and stays a choice of the user.
- Do nothing in simulation mode, without Homebrew, or while another operation is running. After a failure, wait six hours.
- Show the command in the console and the sidebar, and write it in the log, like the one started by hand.
- Notify only about packages that were not announced by the previous check and that the user does not ignore.
- Show the date of the list, read from the files that Homebrew downloads, so that a check made in a terminal counts too. When the
  list is older than a week or its date is unknown, the absence of updates is not shown as safe.

## Consequences

- This is the only scheduled task that changes something. Any other one stays read-only.
- Other Homebrew actions wait while the check is running, usually for a few seconds.
- The check only runs while Nucleus is open with its menu bar item, and macOS chooses the exact time.
- If Homebrew renames the files of its list, the date becomes unknown. The check itself keeps working.
