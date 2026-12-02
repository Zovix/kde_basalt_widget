# Plan — Improved Configuration: Basalt install path + run-script drop-down

## Context

Today the widget's *only* way to configure which server to launch is a free-text
"Run script" field in the *Configure* dialog (`configGeneral.qml`), stored as a
single `runScript` string in `main.xml` / `configGeneral.qml` aliases, and read
in `main.qml` as `root.runScript`. This is brittle: wrong paths, no listing of
what's actually available, no way to discover the right script.

Goal (this release):
1. Configure the Basalt **install path** (directory) instead of the run script.
2. Show a **drop-down** listing all available run scripts found in that
   directory (`run-*.sh`, non-recursive).
3. Start Basalt using the **run script selected in the drop-down**.

Hard break: the old `runScript` config entry is dropped entirely — no legacy
fallback. Existing users re-select install path + script once.

## Approach

- Config (kcfg `General` group, `package/contents/config/main.xml`):
  - New `installPath` (String, default empty).
  - New `runScriptName` (String, default empty) — just the filename, e.g.
    `run-inkling2.sh`.
  - Remove the `runScript` entry entirely (kcfg leaves stale saved values in
    the user's config file harmlessly; no code reads it).
- `configGeneral.qml`:
  - `TextField` + browse `Button` for the install path. Browse opens a
    `FolderDialog` (QtQuick dialog, accessible from the config dialog) to pick
    the directory; the field is pre-filled and editable.
  - `ComboBox` populated by a `FolderListModel` with filter `run-*.sh` based on
    the current install path (re-lists when install path changes). Use the
    selected `fileName` (or `name`) as the selection.
  - Port field unchanged.
- `main.qml`:
  - Read `plasmoid.configuration.installPath` and `.runScriptName`;
    `scriptPath = installPath + "/" + runScriptName` (with `/` join).
  - `canStart`, `basaltToggle.start(scriptPath)`, and the "Set the run script"
    hint text all use the joined path / updated wording.
- `basalttoggle.cpp` / `basalttoggle.h`: **unchanged** — they already take a
  full script path at `start(...)`.
- No changes to `MetricsPoller.qml`, tests, or install.sh beyond docs.
- Docs (`docs/configuration.md`, `README.md`) updated for the new fields.

## Risks / notes

- `FolderListModel` (QtQuick) is in the installable QML modules; the config
  dialog runs inside the plasmoid context so it should resolve. Filter syntax
  `run-*.sh` (case-sensitive). If it misbehaves on this machine (qml CLI hangs,
  QML debug via journalctl), fall back to a small C++ helper (`BasaltScripts`
  QML element) exposing `QDir::entryList(QStringList{"run-*.sh"})`.
- Empty install path / no matching scripts → drop-down shows nothing, and
  `canStart` is false. Start button stays disabled with a hint.
- `FolderDialog` availability in the config dialog: Plasma config dialogs are
  plain `FormLayout` QML; `FolderDialog` from QtQuick.Dialogs works in Plasma 6.

## Files to modify

- `package/contents/config/main.xml` — replace `runScript` with
  `installPath` + `runScriptName`.
- `package/contents/ui/configGeneral.qml` — install path field + browse +
  drop-down; remove `cfg_runScript` alias, add `cfg_installPath` /
  `cfg_runScriptName`.
- `package/contents/ui/main.qml` — derive `runScript` from installPath +
  runScriptName; update `canStart` and hint text.
- `docs/configuration.md`, `README.md` — document new fields.
- (Tests/scripts: `tests/poller_test.sh`, `panel_size_test.sh` use neither
  config — no change. If FolderListModel proves flaky, a tiny
  `tests/config_dialog_probe.qml` can verify drop-down population.)

## Steps

- [x] Update `main.xml` kcfg schema.
- [x] Rewrite `configGeneral.qml` (install path + browse + ComboBox +
  FolderListModel; update aliases).
- [x] Update `main.qml` to derive `runScript` and gate `canStart`.
- [x] Update `docs/configuration.md` + `README.md`.
- [x] Reinstall via `./install.sh`, then manual check in plasmashell:
  Configure → set install path (browse) → drop-down lists run-*.sh → pick one
  → Start/Stop works (do NOT start the server during verification unless the
  user asks; verify Start is enabled and the script path renders).
- [x] Run `tests/poller_test.sh` and `tests/panel_size_test.sh`.

## Verification

- `./tests/poller_test.sh` (20 checks)
- `./tests/panel_size_test.sh` (10 checks)
- `qml_probe`-based config dialog probe (optional) or manual Configure dialog
  inspection after install.
- Do NOT start/stop/kill the Basalt server unless explicitly asked.
