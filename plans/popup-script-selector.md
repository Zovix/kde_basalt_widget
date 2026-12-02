# Plan — Popup run-script drop-down with default fallback

## Context

The widget now has a configuration dialog with an install path field and a
"Run script" drop-down whose selection is the *default* script that the widget
launches on Start. The user wants to be able to pick a different run script
per session, right in the widget popup, without touching the configuration
dialog.

## Requirements (confirmed)

1. Config dialog: after the user has selected the Install Path, keep the
   drop-down listing all found run scripts (unchanged behavior).
2. Label change: "Run script:" → **"Default run script:"**. The config key
   (`runScriptName`) is kept unchanged; only the label changes.
3. Widget popup (`main.qml` fullRepresentation), above the start/stop button:
   - A drop-down listing all `run-*.sh` files found in the configured install
     path (same `FolderListModel` + filter pattern as the config dialog).
   - **Server not running** → drop-down is editable.
   - **Server running** → drop-down is disabled (greyed out), showing the
     last selected value (not reset).
   - Session-only selection (nothing persisted to config).
4. Start logic: if the drop-down has no selection, fall back to the configured
   "Default run script". If neither exists, Start stays disabled with a hint.

## Approach

- `main.qml` (fullRepresentation):
  - New `FolderListModel` (same `run-*.sh` filter, `get(i, "fileName")`
    restore logic) bound to `root.installPath`.
  - New `PlasmaComponents.ComboBox` directly above the start/stop button row:
    - `model: popupScriptsModel`, `textRole: "fileName"`, `currentIndex: -1`
    - `enabled: !metrics.serverReachable && !basaltToggle.running`
    - Display-only concern: selection is a plain QML property in the
      fullRepresentation scope (e.g. `popupScriptName`), initialized to ""
      and NOT persisted.
  - Start button handler:
    `const chosen = popupScriptName || root.runScriptName` →
    `basaltToggle.start(join(root.installPath, chosen))`.
  - `canStart` computed from the effective script (dropdown selection or
    config default), not just the config default.
  - Hint text updated: when nothing is selected and the default is also
    empty, prompt to set the install path and default run script in settings.
- `configGeneral.qml`: only the FormData label text changes ("Default run
  script:"). Alias/proxy behavior, FolderListModel restore, and key are
  unchanged.
- `main.xml`: unchanged.
- Docs: update `docs/configuration.md` label mention; add a popup-selector note
  to `docs/architecture.md` if it lists popup contents.

## Reuse

Same `FolderListModel` + `FolderListModel.Ready` guard + `get(i, "fileName")`
pattern already proven in `configGeneral.qml` (lines ~20-60 of the file).

## Files to modify

- `package/contents/ui/main.qml` — popup drop-down + Start/fallback/hint logic.
- `package/contents/ui/configGeneral.qml` — label text only.
- `docs/configuration.md` — label rename + popup selector description.

## Steps

- [x] Add popup drop-down (FolderListModel + ComboBox) in `main.qml`, above
      the start/stop button; disable when `metrics.serverReachable ||
      basaltToggle.running`.
- [x] Wire Start clicked to dropdown → config-default fallback; update
      `canStart` and hint text accordingly.
- [x] Rename config-dialog label to "Default run script:".
- [x] Update docs.
- [x] Reinstall + run tests; manual check (no server start).

## Verification

- `./tests/poller_test.sh` and `./tests/panel_size_test.sh`.
- Manual: Configure → set install path → drop-down lists run scripts → label
  reads "Default run script:"; popup (not running) → drop-down lists scripts,
  editable, selecting one updates Start target; Start is enabled only when a
  script resolves; with server running, drop-down greys out showing last
  selection.
- Do NOT start the server during verification.
