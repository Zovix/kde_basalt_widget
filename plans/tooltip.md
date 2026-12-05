# Rich hover tooltip for the Basalt widget

## Context

The panel widget currently shows a plain two-line Plasma tooltip
(`toolTipMainText` / `toolTipSubText` in `main.qml`). The Advanced Weather
Widget does hover better: its `CompactView.qml` roots in a
`PlasmaCore.ToolTipArea` with a custom `mainItem` (`TooltipContent.qml`),
and its `main.qml` sets `toolTipMainText: ""` to suppress Plasma's
built-in tooltip. We adopt the same pattern.

## Decisions (settled with user)

- **Content: "status card"** — dot + model header, status line,
  Prefill / Decode rows, Queued row (only when > 0, same rule as the
  popup), and a quiet footer: `Basalt <version> · ctx <max_context>`.
- **Down states: compact card** — when the server is unreachable the
  tooltip shows only dot + "Basalt — stopped" / "Basalt — starting"
  (plus `basaltToggle.action` error text when present). No empty rows.
- **No config** — layout is fixed; no changes to `configGeneral.qml`
  or `main.xml`.

## Reference pattern (weather widget)

- `PlasmaCore.ToolTipArea` as compact-representation root with
  `mainItem: <ContentItem>`; content is a plain `Item` (not a Layout
  root) so `implicitWidth/implicitHeight` size the popup to fit.
- `active:` disabled while the popup is expanded, so hover doesn't pop
  a tooltip over the open full representation.
- Rows: small-font label left, monospace value right — mirrors the
  existing popup metric rows in `main.qml`.

## Approach

### 1. `MetricsPoller.qml` — two new display fields

Parsed in `applyMetrics()` from the already-fetched JSON:

- `property string engineInfo` → `"Basalt " + (data.engine.engine ||
  data.engine.version || "?")` — footer brand/version.
- `property string contextText` → formatted `data.engine.max_context`
  (fallback `data.engine.context`), e.g. `"262144"`; `""` when absent.
  Cleared in `markUnreachable()`.

(Confirmed against the live server: `engine.version`, `engine.engine`,
`engine.max_context` all present in `GET /metrics`.)

### 2. `package/contents/ui/TooltipContent.qml` (new)

Flat anchored layout — same "no nested ColumnLayout/Repeater" constraint
as the popup (2026-12-01 segfault class of bug). Structure:

```
Item root (implicitWidth ≈ 260 like the popup, implicitHeight from content)
├─ reachable ?
│   ├─ header row: dot Rectangle + model name (bold, elided)
│   ├─ status line (small font, dimmed)          [metrics.statusText]
│   ├─ separator (1 px, Kirigami.Theme.neutralTextColor)
│   ├─ Prefill row / Decode row                  [label + monospace value]
│   ├─ Queued row  (visible: queuedRequests > 0)
│   ├─ separator
│   └─ footer (small font, dimmed): "Basalt 0.6.2 · ctx 262144"
│        hidden entirely if engineInfo/contextText both empty
└─ else (compact down card)
    ├─ dot + "Basalt — stopped" / "Basalt — starting"
    └─ error text line (small, dimmed) when lastError/action present
```

Inputs are plain properties (`serverReachable`, `starting`, `modelName`,
`statusText`, `prefillText`, `decodeText`, `queuedRequests`,
`engineInfo`, `contextText`, `downText`) bound from main.qml — the file
stays testable in a bare QQmlEngine like MetricsPoller.qml.

### 3. `CompactRepresentation.qml` — host the tooltip

- Root `Item` → `PlasmaCore.ToolTipArea` (`import org.kde.plasma.core
  as PlasmaCore`); subclass keeps all current sizing/`Layout.*`/
  `Accessible.*` untouched, so `panel_size_test.sh` geometry is unchanged.
- `mainItem: TooltipContent { ... }` with inputs bound from the rep's
  existing properties plus new pass-throughs.
- New property `expanded: false`, bound from main.qml;
  `active: !expanded` so no tooltip while the popup is open.
- Existing `MouseArea` stays for click-to-expand (the weather widget
  does exactly the same inside its ToolTipArea).

### 4. `main.qml` — wiring

- Set `toolTipMainText: ""` and remove `toolTipSubText` (suppress the
  built-in tooltip; ToolTipArea owns hover now — weather widget precedent).
- Pass into `CompactRepresentation`: `expanded: root.expanded`, plus the
  down-state text (`root.starting ? "starting" : "stopped"`,
  `basaltToggle.action` error passthrough) and the new poller fields.

### 5. `tests/poller_test.sh` — extend

Add checks for `engineInfo` / `contextText`:
- fixture with `engine.engine` + `max_context` → exact strings;
- fixture without them → empty strings, no crash;
- unreachable case → fields cleared (alongside existing checks).

## Files to modify

- `package/contents/ui/MetricsPoller.qml`
- `package/contents/ui/TooltipContent.qml` (new)
- `package/contents/ui/CompactRepresentation.qml`
- `package/contents/ui/main.qml`
- `tests/poller_test.sh`
- `docs/` — one-line mention of the tooltip in architecture/testing docs.

## Reuse

- Row rendering pattern (label left / monospace value right, small-font
  dimmed labels): `main.qml` fullRepresentation metric rows — copy the
  anchor technique, not the code wholesale (flat, no Repeater).
- Dot color logic: `root.dotColor` in `main.qml` (pass in, don't duplicate).
- Down-state wording: existing `toolTipMainText` ternaries in `main.qml`.

## Steps

- [x] 1. MetricsPoller: add `engineInfo` / `contextText`, parse + clear.
- [x] 2. Extend `tests/poller_test.sh`; run it (20 → ~25 checks).
- [x] 3. Write `TooltipContent.qml` (flat anchored rows, down-card variant).
- [x] 4. Swap CompactRepresentation root to `PlasmaCore.ToolTipArea`,
        add `expanded` property + `mainItem` wiring.
- [x] 5. main.qml: suppress built-in tooltip, pass new bindings.
- [x] 6. qmllint all touched files; run poller + panel_size tests.
- [x] 7. Update `docs/architecture.md` file table (+ testing.md if check
        count changes).

## Verification

- `/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml -I ~/.local/lib64/qml`
  on main.qml, CompactRepresentation.qml, TooltipContent.qml,
  MetricsPoller.qml — baseline: main.qml 3× missing-property + ~52×
  unqualified; other files clean (TooltipContent must be clean).
- `./tests/poller_test.sh` — extended checks green.
- `./tests/panel_size_test.sh` — unchanged: ToolTipArea must not alter
  the panel footprint or click-to-expand.
- Manual (live server running, read-only): hover panel icon while
  serving → status card; stop state → compact down card; open the popup
  and hover again → no tooltip; click still toggles the popup.