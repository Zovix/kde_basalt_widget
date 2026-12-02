# HANDOFF — Basalt LLM Widget (Plasma 6)

Session-state snapshot + durable operating notes. Current state as of
2026-12-01 (end of the "known gaps 1-3" session: switchWidth warning fixed,
popup-size doc reconciled, git repo initialized).

## Current state (verified)

- Widget is placed in the panel (container 23, applet 127). Popup is 298×120;
  the compact representation (dot + model + decode rate) is unchanged by
  everything below.
- The widget launches the Basalt server as the transient **user** unit
  `basalt-server.service` (`systemd-run --user --property=Type=exec
  --property=TimeoutStopSec=10s ...`), so the server is **not** tied to
  plasmashell's cgroup. It survives plasmashell restarts. Stop =
  `systemctl --user stop basalt-server.service`.
- Live state (verified 2026-12-01): `basalt-server.service` **active** in the
  user manager, owner `theely` (Main PID 104960, engine PID 105000, started
  20:02:06, loads ~15.6 GiB), in `app.slice/basalt-server.service`. The
  system-manager `basalt-server.service` (the root-unit bug) is gone. plasmashell
  is running pid 106231 (started after the widget-managed unit, so the restart
  survival check already passed on the current server).
- Tests green: `poller_test.sh` 20/20, `panel_size_test.sh` 10/10.
  Functional logic is unchanged; the docs (README/MILESTONES) are current.

## Pending work — see MILESTONES.md, not here

No time-sensitive state lives in this file. Pending items are recorded in the
**"Known gaps / pending work"** section of `MILESTONES.md` (priority-ordered):
optional polish (version bump beyond 0.1.0; i18n deliberately deferred).
Everything else — the switchWidth warning (live-verified), the config dialog
and popup (eyeballed by the user on 2026-12-01), the crash-on-expand fix
(verified by the user), the icon (approved by the user, deployed), git, the
qmllint pass, and the CMake warning cleanup — is closed.

## Do NOT

- Do not start, stop, kill or signal the Basalt server (`~/Builds/basalt`, port
  8080) during testing **unless the user explicitly asks** (read-only
  `GET /metrics` polling is fine). The live server is currently running and
  serves the monitor page.
- Do not restart plasmashell **without telling the user first** — with this
  being a Plasma panel, the restart blanks it briefly. (The 2026-12-01
  restart is done now and no longer kills the widget-managed server — it runs
  as the `basalt-server.service` user unit. Neither do legacy servers, once
  migrated.)
- Do not `kquitapp6 plasmashell` — the shell is a systemd user service with
  `Restart=on-failure`; a clean exit leaves you with no panel, no desktop icons
  and no Alt+F2/krunner. `systemctl --user start plasma-plasmashell.service`
  recovers.
- Do not `git commit`/`push` without asking. The repo is now a git repo
  (initialized 2026-12-01; the initial commit landed in the same pass).

## Durable operational notes (not session state — safe to keep forever)

- This **is** the user's live desktop (`DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-1`).
- Qt's console output is swallowed (`print()`, `console.log`, `qWarning` produce
  nothing) unless you install a `qInstallMessageHandler` — the **journal** still
  has everything: `journalctl --user -u plasma-plasmashell.service`.
- plasmashell is a systemd user service (`Type=dbus`, `BusName=org.kde.plasmashell`,
  `Restart=on-failure`), restarted via
  `systemctl --user restart plasma-plasmashell.service`.
- **The `qml`/`qml6` CLI hangs on this machine** — use `tests/qml_probe.cpp`
  instead.
- **Identifier clash in plasmoid QML**: `toggle` is a bad id inside the plasmoid
  scope (throws on use); `basaltToggle` / `metrics` / `root` are safe.
- QML components are found at `<importpath>/org/kde/basaltwidget/qmldir`;
  never point import paths at `build/` (it mirrors the URI since the
  `OUTPUT_DIRECTORY` fix, but the installed-layout copy under `~/.local/` is
  the canonical one — install.sh is the only supported path).
- `Kirigami.Units.fontMetrics` does not exist; use `Kirigami.Theme.defaultFont` /
  `.smallFont`. `Kirigami.Theme.textColor` works in both plasmashell and a bare
  `QQmlEngine`.
- `Qt.exit(code)` emits `QQmlEngine::exit(int)`, **not** `quit()`.
- `XMLHttpRequest` works fine in this Qt 6 QML.
- Plasma 6's panel is a **Layout**: the compact representation must set
  `Layout.preferredWidth/Height` (not just `implicitWidth/Height`) and keep its
  painted content inside that width — `CompactRepresentation.qml` does this and
  `tests/panel_size_test.sh` enforces it. Keep the label capped + elided and the
  content row left-anchored.

## Useful commands

```sh
cmake -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build   # rebuild plugin
./install.sh                                                      # redeploy plugin + plasmoid
systemctl --user restart plasma-plasmashell.service               # pick it up (see Do NOT)
./tests/poller_test.sh                                            # 20 checks
./tests/panel_size_test.sh                                        # 10 checks
systemctl --user status basalt-server.service                     # unit-managed server state
```

Environment facts (not part of this snapshot): Qt 6.12.1, CMake 4.5.1,
CachyOS/Arch; `QML_IMPORT_PATH` is exported via
`~/.config/environment.d/kde-plasma-qml-import.conf` (read by systemd --user) and
`~/.config/plasma-workspace/env/basalt-widget.sh` (classic startplasma). Do not
put `build/` on the import path.
