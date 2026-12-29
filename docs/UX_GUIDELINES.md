# Interface guidelines

Each page must quickly answer four questions: where am I, what am I looking at, what was found and on what evidence, and what can
I do safely?

## Navigation

- The Overview and the six groups of the sidebar do not change without a strong reason. A small feature joins an existing page.
- Each piece of data has one main page. The others show a summary and a link: the Overview never repeats the logic of a page.
- A finding ignored in one place is ignored everywhere, stays listed under "Ignored findings" and is never shown as safe.
- The Overview changes nothing. Each finding opens the page that handles it.

## Wording

- Describe facts: "Firewall turned off", not "Vulnerable Mac". Never a grade or a score.
- Keep "turned off", "unknown", "not accessible" and "not applicable" apart.
- Say when a result is partial, and what is missing.
- Present a size to free as an estimate.
- Never call an action reversible if it is not.
- Write in French in the code, translate in English, and let the system format dates, sizes and numbers.

## States

Each page handles: ready, loading with progress, empty, complete, partial, missing permission, error, confirmation, result.

## Components

Use the shared components before creating a view.

| Need | Component |
| --- | --- |
| Row of an inventory | `ItemRow`, `RowIcon`, `CleanupRow` when it can be selected |
| Group of related rows | `CardSection`, `CardRow`, `RowChevron` when the row opens a page |
| Key figure | `StatTile`, inside `TileButton` when it opens a page |
| Filter by category | `FilterTiles`, `CleanupFilterBar` for a list with checkboxes |
| Parts of a whole | `SegmentBar`, always with its legend and values |
| Change over time | `HistoryChart` |
| State or confidence | `Badge` |
| Long task | `Activity` and `WorkProgressView` |
| Result of a deletion | Toast, already added by `AppState.clean` |
| End of a task on another page | Toast that opens the page, added by `AppState.end(_:with:)` |

Use a chart only when it explains a change or a proportion. No decorative statistic.

## Appearance

- Colors come from `UI/DesignSystem` and `Assets.xcassets`, never from a view. Purple is the color of Nucleus:
  [Decision 2](DECISIONS/0002-keep-the-existing-interface.md).
- Green means safe, amber needs attention and red is critical. A color never carries a state alone: add a symbol or a word.
  The legend of `SegmentBar` is the exception, where green and amber only separate categories.
- SF Pro for the interface, SF Mono for paths, identifiers and technical output.
- Check each page in light and dark, in French and English, and at the smallest window size.

## Accessibility

- Every action can be reached with the keyboard. `Esc` closes a sheet.
- An icon-only button has a label. A repeated button names its row, with `accessibilityLabel(_:of:)`: "Stop..., node".
- A decorative chart is hidden from VoiceOver when its value is already written.
- Animations follow the Reduce Motion setting.
