# Basalt LLM Widget (Plasma 6)

<p align="center">
  <a href="package/contents/images/icon.svg">
    <img src="package/contents/images/icon.svg" alt="Basalt LLM Widget icon" width="120">
  </a>
</p>

A Plasma 6 widget that talks to a local [Basalt](https://github.com/jesdga95/basalt)
LLM Inference Engine:

- toggle the Basalt server on/off, with an indicator dot (green = serving),
- show the model currently served,
- show live prefill / decode throughput in tokens/s.

## Architecture

Plasma 6 plasmoid (`package/`, QML) + a small C++ QML module (`src/`).

| piece | responsibility |
|---|---|
| `src/basalttoggle.{h,cpp}` | C++ `BasaltToggle` (QML_ELEMENT): launch the run script via `systemd-run --user` (transient unit `basalt-server.service`, survives plasmashell restarts), `systemctl --user stop` on Stop (SIGTERM, 10 s grace, automatic SIGKILL), expose `running` / `managed` / `action`. Pidfile only kept as a legacy fallback for pre-2026-12-01 servers. |
| `package/contents/ui/MetricsPoller.qml` | polls `GET http://127.0.0.1:<port>/metrics` every 2 s and turns the JSON into display strings. Pure QML, unit-tested. |
| `package/contents/ui/main.qml` | `PlasmoidItem`: `compactRepresentation` (panel) + `fullRepresentation` (popup/desktop). |
| `package/contents/config/*`, `ui/configGeneral.qml` | settings: `runScript`, `port`. |

Only a server the widget itself started is ever signalled (`managed`). A server
started outside the widget is reported as such and its Stop button is disabled.

## Requirements

- Plasma 6 at runtime (provides `org.kde.plasma.*`, Kirigami).
- Build: Qt6 ≥ 6.5 dev files (`Qt6::Core`, `Qt6::Qml`) + CMake ≥ 3.20. No ECM, no KF6 dev headers.
- Tests: `python3` (fake metrics server) and a C++ compiler.

## Build and install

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

## Tests

```sh
./tests/poller_test.sh      # 20 checks: MetricsPoller.qml vs a fake /metrics + a dead port
./tests/panel_size_test.sh  # 10 checks: CompactRepresentation.qml never paints wider
                            #           than the panel slot it asks for
```

Lint (optional, but catches typos in Plasma/Kirigami APIs). `qmllint` ships
in `qt6-declarative` but is not on `PATH` in most distros; on this machine it
lives at `/usr/lib/qt6/bin/qmllint`:

```sh
/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml -I ~/.local/lib64/qml \
    package/contents/ui/main.qml \
    package/contents/ui/CompactRepresentation.qml \
    package/contents/ui/MetricsPoller.qml
```

`CompactRepresentation.qml` and `MetricsPoller.qml` lint clean; `main.qml`
reports only the two expected categories — `missing-property` notes on the
KConfig map (`runScript`/`port`) and `unqualified` notes on IDs used from
outer scopes inside nested components.

## Configuration

Right-click the widget → *Configure*:

- **Run script** — Basalt run script to launch (default
  `/home/theely/Builds/basalt/run-inkling2.sh`). The script `exec`s the server,
  so the spawned PID *is* the server PID.
- **Port** — metrics port (default `8080`).

## Notes on the QML (post-crash)

The **full representation avoids nested `ColumnLayout`/`RowLayout` and
`Repeater` delegates** on purpose. The nested-layout + Repeater pattern
segfaulted Qt's layout engine (`QGridLayoutEngine` →
`qmlAttachedPropertiesObject`) when the popup expanded, crashing plasmashell
(2026-12-01). The popup is now a flat single-level layout with anchor-positioned
rows and static metric rows (Queued row toggled via `visible:`), keeping the
same visual design.

## Notes on the C++ QML module

`qt_add_qml_module` + `QML_ELEMENT` is the whole registration story:

- `BasaltToggle` carries `QML_ELEMENT`; qmltyperegistrar then generates
  `basalttoggle_qmltyperegistrations.cpp`, which defines
  `qml_register_types_org_kde_basaltwidget()` **and** a
  `QQmlModuleRegistration` static object. That static object is what makes the
  engine accept `import org.kde.basaltwidget`.
- The generated file `#include`s type headers **by basename**, so
  `target_include_directories(basalttoggle PRIVATE src)` is required — without
  it the types silently vanish from the generated registrations (and the module
  becomes unimportable).
- Hand-written `qmlRegisterType` in a function named
  `qml_register_types_<uri>` is **dead code**: nothing calls it (the older
  `QQmlExtensionPlugin::registerTypes()` API is the only path Qt calls by name).
- Install **both** `.so` files plus `qmldir` and `basalttoggle.qmltypes` into the
  same `lib64/qml/org/kde/basaltwidget/` directory; CMake gives the plugin an
  `$ORIGIN` runpath so the backing library resolves there.

## Disclaimer

Start/Stop are explicit user actions. Do **not** press Stop while something
depends on the running Basalt server — stopping it terminates model serving.
The widget polls `/metrics` read-only every 2 s and never sends anything else
to the server.
