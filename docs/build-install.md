# Build and install

Requirements:

- Plasma 6 at runtime (provides `org.kde.plasma.*`, `org.kde.kirigami`, and
  `org.kde.kcmutils` — the config page roots itself in `KCM.SimpleKCM`).
- Build: Qt6 ≥ 6.5 dev files (`Qt6::Core`, `Qt6::Qml`) + CMake ≥ 3.20. No ECM, no KF6 dev headers.
- Tests: `python3` (fake metrics server) and a C++ compiler.

The version exists in **one** place: `package/metadata.json` →
`KPlugin.Version`. `CMakeLists.txt` reads it with `string(JSON)` and feeds it to
`project(... VERSION ...)`, so cutting a release means editing a single field
(plus the `CHANGELOG.md` entry, the annotated tag, and the GitHub release). A
missing or non-`x.y.z` value fails configure with a fatal error naming the file.

```sh
./install.sh
```

Builds the QML module, then installs:

- plugin → `~/.local/lib64/qml/org/kde/basaltwidget/`
- plasmoid → `~/.local/share/plasma/plasmoids/org.kde.basaltwidget/`
- icon → `~/.local/share/icons/hicolor/scalable/apps/org.kde.basaltwidget.svg`
  (referenced by name in `metadata.json`)
- `QML_IMPORT_PATH` in `~/.config/environment.d/kde-plasma-qml-import.conf` **and**
  `~/.config/plasma-workspace/env/basalt-widget.sh`. Both are needed:
  Plasma 6 runs plasmashell as a *systemd user service* (which only reads
  `environment.d`), while `plasma-workspace/env` covers classic session startups.
  Without `QML_IMPORT_PATH` the widget fails with
  `module "org.kde.basaltwidget" is not installed`, because Qt's default import
  path contains only `/usr/lib/qt6/qml`.

Then restart the shell — **use the service, not `kquitapp6`**:

```sh
systemctl --user restart plasma-plasmashell.service
```

> `kquitapp6 plasmashell` stops the service cleanly, and `Restart=on-failure`
> does **not** fire for a clean exit — you are left with no panel, no desktop
> icons and no Alt+F2/krunner. Recover with
> `systemctl --user start plasma-plasmashell.service`.

Finally add the widget through *Add Widgets… → Basalt LLM Widget*.

> **Restart plasmashell does not kill a widget-started server.** Since
> 2026-12-01 the widget launches the server as the transient user unit
> `basalt-server.service` via `systemd-run --user`, so the server runs in its own
> cgroup — outside `plasma-plasmashell.service` — and survives plasmashell
> restarts. Stop still works the same way: the widget runs `systemctl --user
> stop basalt-server.service` (SIGTERM, 10 s grace, SIGKILL), and the popup
> shows the same managed/unmanaged states. A server started by the widget
> *before* 2026-12-01 (detached subprocess or the pidfile) is kept alive and
> reported as managed via the legacy pidfile fallback; it will still be reaped
> if plasmashell is restarted.
