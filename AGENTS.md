# AGENTS.md — Basalt LLM Widget (Plasma 6)

## Project overview

A Plasma 6 widget that toggles a local [Basalt](https://github.com/jesdga95/basalt)
LLM Inference Engine and reports indicator dot / model / live prefill/decode
throughput. Architecture:

- `package/` — the Plasma 6 plasmoid (QML): `contents/ui/main.qml` (panel
  compact + popup/desktop full representation), `contents/ui/MetricsPoller.qml`
  (polls `GET http://127.0.0.1:<port>/metrics` every 2 s, JSON→display strings),
  `contents/ui/CompactRepresentation.qml`, config in `contents/config/*` +
  `ui/configGeneral.qml` (`installPath`, `runScriptName`, `port`).
- `src/basalttoggle.{h,cpp}` — C++ `BasaltToggle` (`QML_ELEMENT`): launches the
  run script via `systemd-run --user` (transient unit `basalt-server.service`),
  `systemctl --user stop` on Stop (SIGTERM, 10 s grace, automatic SIGKILL).
  State comes from `unitState()` (raw `systemctl --user is-active` output:
  active / inactive / activating / deactivating / **failed**); Start first runs
  `systemctl --user reset-failed`, because a unit left in `failed` makes
  systemd-run refuse that unit name forever. `action` is rewritten whenever the
  observed unit state changes, so an old error cannot outlive the state that
  caused it. Exposes `running` / `managed` / `action`. Pidfile is legacy only.
  `BASALT_WIDGET_UNIT` overrides the unit name — a test seam (`tests/toggle_test.sh`).
- `CMakeLists.txt` — `qt_add_qml_module` (URI `org.kde.basaltwidget`).
- `tests/` — `poller_test.sh` (66 checks), `panel_size_test.sh` (10 checks),
  `toggle_test.sh` (27 checks: C++ lifecycle vs fake systemctl/systemd-run),
  `qml_probe.cpp` (tiny QML runner).

## Setup / build / install

```sh
./install.sh                                # build + install plugin + plasmoid
# or manually:
cmake -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build
```

`install.sh` installs the plugin to `~/.local/lib64/qml/org/kde/basaltwidget/`
and the plasmoid to `~/.local/share/plasma/plasmoids/org.kde.basaltwidget/`,
writes `QML_IMPORT_PATH` into both `~/.config/environment.d/kde-plasma-qml-import.conf`
(systemd --user) and `~/.config/plasma-workspace/env/basalt-widget.sh`
(classic startplasma), then to the icon dir. After install, restart plasmashell:

```sh
systemctl --user restart plasma-plasmashell.service
```

## Tests / lint

```sh
./tests/toggle_test.sh      # 27 checks: BasaltToggle lifecycle against FAKE systemctl /
                            #           systemd-run + BASALT_WIDGET_UNIT, so the real
                            #           basalt-server.service is never named (asserted)
./tests/poller_test.sh      # 66 checks: MetricsPoller.qml vs fake /metrics + dead port
./tests/panel_size_test.sh  # 10 checks: CompactRepresentation never paints wider
                            #           than the panel slot it asks for
```

`toggle_test.sh` needs `moc`, which is not on `PATH` here and not in
`/usr/lib/qt6/bin` or `/usr/lib/qt6/libexec` either — it is **`/usr/lib/qt6/moc`**
(override with `MOC=/path/to/moc`).

Lint (qmllint ships in `qt6-declarative` but is not on `PATH` on this machine):

```sh
/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml -I ~/.local/lib64/qml \
    package/contents/ui/main.qml \
    package/contents/ui/CompactRepresentation.qml \
    package/contents/ui/MetricsPoller.qml \
    package/contents/ui/configGeneral.qml \
    package/contents/config/config.qml
```

Expected baseline: `main.qml` = 3 × `missing-property` on the KConfig map
(`installPath` / `runScriptName` / `port`) plus ~52 × `unqualified` on IDs used
from outer scopes; the other four files are clean (qualify calls into the page
root — `page.reconcileSelection()` — to keep `configGeneral.qml` that way).
Two further QML warnings that show up in the journal are Plasma's own, not ours
— see *Known upstream QML warnings* in `docs/testing.md` before chasing them.

## Hard constraints / safety

- **Do not start, stop, kill or signal the Basalt server** (`~/Builds/basalt`,
  port 8080) during testing unless the user explicitly asks. Read-only
  `GET /metrics` polling is fine.
- **Do not restart plasmashell without telling the user first** — it blanks
  the panel briefly. If you must:
  `systemctl --user restart plasma-plasmashell.service`.
- **Do not `kquitapp6 plasmashell`** — the shell is a systemd user service with
  `Restart=on-failure`; a clean exit leaves no panel/desktop icons/Alt+F2.
  Recover with `systemctl --user start plasma-plasmashell.service`.
- Do not `git commit`/`push` without asking.
- This is the user's live desktop (`DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-1`).

## Environment facts (durable — not session state)

- Qt 6.12.1, CMake 4.5.1, CachyOS/Arch. Qt's console output is swallowed
  (`print()`, `console.log`, `qWarning` produce nothing) — use
  `journalctl --user -u plasma-plasmashell.service` instead.
- `plasmashell` is a systemd user service (`Type=dbus`,
  `BusName=org.kde.plasmashell`, `Restart=on-failure`); restart via
  `systemctl --user restart plasma-plasmashell.service`.
- **The `qml`/`qml6` CLI hangs on this machine** — use `tests/qml_probe.cpp`
  instead.
- **`FolderListModel` falls back to the process' current directory** when its
  `folder` is empty or cannot be resolved: a bogus path reports `Ready` with the
  CWD entries listed, and `FolderListModel.Error` is not exposed to QML at all.
  Never treat `count` as meaningful unless the path is absolute — `main.qml` and
  `configGeneral.qml` gate on `installPathUsable` and leave the combo's `model`
  null otherwise.
- Config-dialog `cfg_<key>` aliases must target a property, and they may target
  one on the page root itself (`property alias cfg_runScriptName:
  page.runScriptNameValue`). Do **not** park the value on a child `Item` of a
  `Kirigami.FormLayout`: the Item is laid out as an extra empty form row (+8 px).
- **A config page needs a padded root.** `Kirigami.FormLayout` has no `padding`
  or `*Margin` property at all, and `Layout.topMargin` on it is inert, because
  `Kirigami.ScrollablePage` (the base of `KCM.SimpleKCM`) puts children in a
  plain `Item`, not a Layout. Root the page in `KCM.SimpleKCM`
  (`org.kde.kcmutils`, already in Plasma) and put the insets on an `Item` wrapper
  with `anchors.fill` + `anchors.topMargin` — SimpleKCM only adds its own 6 px
  Breeze margin, and `topPadding` etc. are bound internally and cannot be
  overridden from the instance.
- Identifier clash in plasmoid QML: `toggle` is a bad id inside the plasmoid
  scope; `basaltToggle` / `metrics` / `root` are safe.
- QML components are found at `<importpath>/org/kde/basaltwidget/qmldir`; never
  point import paths at `build/` — install via install.sh only.
- `Kirigami.Units.fontMetrics` does not exist; use `Kirigami.Theme.defaultFont`
  / `.smallFont`. `Kirigami.Theme.textColor` works in both plasmashell and a
  bare `QQmlEngine`.
- `Qt.exit(code)` emits `QQmlEngine::exit(int)`, **not** `quit()`.
- `XMLHttpRequest` works fine in this Qt 6 QML.
- Plasma 6 panel is a **Layout**: the compact representation must set
  `Layout.preferredWidth/Height` (not just `implicitWidth/Height`) and keep
  painted content inside that width — `tests/panel_size_test.sh` enforces it.
  Keep the label capped + elided and the content row left-anchored.

## QML / C++ gotchas

- The full popup avoids nested `ColumnLayout`/`RowLayout` and `Repeater`
  delegates on purpose — that pattern segfaulted the layout engine and crashed
  plasmashell (2026-12-01). Keep the popup a flat single-level layout with
  anchor-positioned rows and static metric rows (Queued row toggled via
  `visible:`).
- **`fullRepresentation` must be a `ColumnLayout` (or an item whose direct
  children carry `Layout.*` attached properties).** Plasma's
  `AppletQuickItem::connectLayoutAttached` walks the representation's direct
  children for `Layout.preferredWidth/Height` etc. and propagates them to
  size the popup. An `Item` wrapper around the layout matches nothing, the
  popup sticks at a stale height, and the journal shows
  "The fullRepresentation … is not an Item". Diagnosed 2026-12-05.
- **`Column`/positioner `implicitHeight` collapses to 0 when a child binds
  its width to the positioner or an ancestor** (Qt 6.12, reproduced headless
  with `tests/qml_probe.cpp`): the popup's chip stack measured zero and got
  clipped. Stack conditional chips with a visible-aware y chain
  (`chipN.y = chipPrev.y + (chipPrev.visible ? rowH : 0)`) and compute the
  block height from a `chipCount` property instead of a positioner.
- `qt_add_qml_module` + `QML_ELEMENT` is the whole registration story. The
  generated `*_qmltyperegistrations.cpp` `#include`s type headers **by basename**,
  so `target_include_directories(basalttoggle PRIVATE src)` is required.
  Hand-written `qmlRegisterType` is dead code — do not add it.
- Install **both** `.so` files plus `qmldir` and `basalttoggle.qmltypes` into
  the same `lib64/qml/org/kde/basaltwidget/` dir; CMake gives the plugin an
  `$ORIGIN` runpath.

## Repo layout notes

- `README.md` — slim overview; see `docs/` for details.
- `docs/` — architecture, build/install, testing, configuration.
- `plans/milestones.md` — milestone history + priority-ordered known gaps/pending work.
- `plans/` — design notes (e.g. `systemd-run-launch.md`).
- `.gitignore` — build artifacts.
- **Version:** only `package/metadata.json` → `KPlugin.Version`. `CMakeLists.txt`
  parses it (`string(JSON)`) for `project(... VERSION ...)`; do not re-add a
  second version literal there.
