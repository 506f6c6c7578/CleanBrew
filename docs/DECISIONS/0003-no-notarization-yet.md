# 3. Publish without notarization for now

**Status:** accepted, to be reviewed

## Context

Notarization requires a Developer ID certificate, which comes with a paid Apple Developer account. Nucleus is free and signed with
a local certificate.

## Decision

- Keep the local certificate. It gives the application a stable identity, so macOS keeps its permissions after an update.
- Sign updates with a Sparkle key, checked before the archive is opened.
- Explain the manual approval of the first launch in the README.
- Never suggest removing the quarantine mark or turning Gatekeeper off.

## Consequences

macOS blocks the first launch until the user approves it. Library validation stays disabled so that Sparkle can load. Both
disappear with a Developer ID: it stays in the [roadmap](../../ROADMAP.md) as the last step of phase 0.
