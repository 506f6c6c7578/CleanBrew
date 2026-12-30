# Roadmap

This file is the only source of truth for what is done and what comes next. The phases have no dates. A phase starts when the
previous one has met its exit criteria. Phase 0 is the exception: notarization depends on an Apple account, so the next phases
started without waiting for it.

`[x]` is done, `[ ]` is not. An item that is only partly done stays unchecked, and says what is missing.

## Principles

1. Safety of operations and protection of data.
2. Reliable results, and a way back whenever one exists.
3. Measured performance.
4. A clear and accessible interface.
5. New features, only when they solve a concrete problem.

A feature that adds complexity, permissions or risk without solving a concrete problem does not belong in Nucleus.

## Phase 0: Audit and stabilization

- [x] Map the modules, services and permissions: [Architecture](docs/ARCHITECTURE.md).
- [x] List the operations that only read and those that change something: [Operations](docs/ARCHITECTURE.md#operations).
- [x] Give read commands a time limit and cap captured output: [Decision 1](docs/DECISIONS/0001-command-time-limits.md).
- [x] Turn off every switch that changes something in simulation mode.
- [x] Run the tests, the translation check and a build on every pull request.
- [x] Document the supported versions: macOS 14 or later, Apple Silicon.
- [x] Test the interface: navigation, filters, settings, updates and accessibility of each page.
- [ ] Test the sensitive functions. File associations and keyboard blocking have no automated test, because they act on the
      session of the person running the tests.
- [ ] Sign with a Developer ID and notarize. This requires a paid Apple Developer account:
      [Decision 3](docs/DECISIONS/0003-no-notarization-yet.md).

**Exit criteria:** critical features are tested, dangerous operations share the same safeguards, and a release is reproducible.

## Phase 1: Overview and consistency

- [x] Rework the Overview without changing the navigation.
- [x] Show the recent activity, with a link to the log.
- [x] Say what could not be checked instead of leaving it out.
- [x] Export an anonymous diagnostic report, shown in full before it is saved.
- [x] Share the same rows, tiles, cards and charts between pages.
- [x] Ignore a finding, everywhere at once, until it gets worse or involves a new item.
- [ ] Check every page with VoiceOver and the keyboard alone. Tests check the names of the buttons of each page, the full
      manual check has not been done.

**Exit criteria:** a user understands the state of the Mac and knows where to act.

## Phase 2: Security and trust

- [x] Link each protection to its setting and to the Apple page that explains it.
- [x] Add a trust sheet for each application: publisher, identifier, signature, notarization, origin, permissions and date.
- [x] Say when notarization cannot be confirmed or when permissions cannot be read.
- [x] Test protections that do not answer and permissions that cannot be read.
- [x] Report new startup items.
- [ ] Let Nucleus check its own signature and show the result.

**Exit criteria:** each finding can be explained and reproduced, and never claims to detect what cannot be observed.

## Phase 3: Storage and performance

- [x] Show how the disk is used, by category.
- [x] Bring the cleanup opportunities together, and keep what can be recreated apart from personal files.
- [x] Keep an optional local history of the available space.
- [ ] Filter by category, size and location in every list. Lists with checkboxes have a search and filters by category and size. The
      other lists only have a search, and there is no filter by location.
- [x] Compare the estimated space with the space really freed after a cleanup.
- [x] Open, check, extract and create archives, with an isolated tool: [Decision 4](docs/DECISIONS/0004-bundle-7-zip.md).
- [ ] Edit an existing archive, by adding or removing files.
- [ ] Measure the processor, memory and disk cost of each scan on large disks.
- [ ] Test very large folders and special files.

**Exit criteria:** scans are fast, accurate and can be cancelled, and never lead to an unexpected deletion.

## Phase 4: Network and development

- [x] Diagnose DNS: server used, answer and duration.
- [ ] Test connectivity and latency, only on request.
- [ ] Show network interfaces and routes.
- [x] Show Docker and Podman containers and their logs, read-only.
- [ ] Point out conflicts between installed runtimes.

**Exit criteria:** optional tools stay optional, and their absence never blocks the rest of the application.

## Phase 5: Limited automation

- [x] Scheduled diagnostics, read-only: the Overview can run every day or every week, and only reports new findings.
- [x] Scheduled Homebrew check, off by default, that never updates a package: [Decision 5](docs/DECISIONS/0005-scheduled-homebrew-check.md).
- [ ] Configurable reminders. The one about inactive projects can only be turned on or off.
- [ ] Local periodic reports.
- [ ] History and cancellation of scheduled tasks.

**Exit criteria:** automation can never delete anything silently.

## Out of scope

Antivirus or EDR, network firewall, automatic cleanup, arbitrary scripts, cloud sync, user accounts, autonomous assistant, iOS
companion, enterprise management and extension marketplace.
