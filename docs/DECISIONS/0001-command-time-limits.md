# 1. Give read commands a time limit

**Status:** accepted, version 2.8.0

## Context

Nucleus reads part of its information from command line tools such as `nettop`, `mdutil` or `fdesetup`. One that never answers
used to block its page for good, and an endless output could fill the memory.

## Decision

- `Command` has an optional `timeout`. Every command that only reads sets one, from 10 to 60 seconds depending on the tool.
- `CommandRunning.run` stops a command that returns more than 64 MB.
- A command that is stopped gives an error or an unknown state, never a safe one.
- Commands that change something have no time limit: stopping Homebrew or a cleanup halfway would do more harm than waiting.

## Consequences

A very slow Mac may show "unknown" where the answer would have come later. Refreshing the page tries again. A new read command
must set its time limit.
