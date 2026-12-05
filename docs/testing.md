# Tests and lint

```sh
./tests/toggle_test.sh      # 27 checks: src/basalttoggle.cpp lifecycle (start, crash
                            #           recovery, stop, validation messages) driven
                            #           against fake systemctl/systemd-run binaries
./tests/poller_test.sh      # 27 checks: MetricsPoller.qml vs a fake /metrics + a dead port
./tests/panel_size_test.sh  # 10 checks: CompactRepresentation.qml never paints wider
                            #           than the panel slot it asks for
```

`toggle_test.sh` runs the real `BasaltToggle` code with `BASALT_WIDGET_UNIT` set
to a throwaway unit name, a sandbox `PATH` (fake `systemctl` / `systemd-run`) and
a sandbox `HOME`, so nothing in the real systemd user manager is touched — the
test itself asserts the real `basalt-server.service` never appears in the call
log. Its fake `systemd-run` reproduces systemd's refusal to reuse a unit that is
still loaded in `failed` state, which is what makes the start-after-crash
regression check meaningful. `moc` is needed and lives at `/usr/lib/qt6/moc` on
this machine (override with `MOC=`).

Lint (optional, but catches typos in Plasma/Kirigami APIs). `qmllint` ships
in `qt6-declarative` but is not on `PATH` in most distros; on this machine it
lives at `/usr/lib/qt6/bin/qmllint`:

```sh
/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml -I ~/.local/lib64/qml \
    package/contents/ui/main.qml \
    package/contents/ui/CompactRepresentation.qml \
    package/contents/ui/TooltipContent.qml \
    package/contents/ui/MetricsPoller.qml \
    package/contents/ui/configGeneral.qml \
    package/contents/config/config.qml
```

Expected output is only these two categories:

- `missing-property` — 3 in `main.qml`, on the KConfig map
  (`installPath` / `runScriptName` / `port`); the keys exist at runtime,
  qmllint just cannot see into `KConfigPropertyMap`.
- `unqualified` — IDs used from outer scopes inside nested components
  (`main.qml` ~60). `pragma ComponentBehavior: Bound` would silence them;
  deliberately not applied.

`CompactRepresentation.qml`, `MetricsPoller.qml`, `configGeneral.qml` and
`config/config.qml` are clean. Functional logic is covered by the three scripts above.

## Known upstream QML warnings (not ours — do not chase)

Both of these appear in `journalctl --user -u plasma-plasmashell.service` and
look like our bugs. They are not, and neither has a local workaround.

**1. `QML ComboBox: Binding loop detected for property "implicitWidth"`**
(reported at our `main.qml` popup combo and `configGeneral.qml` script combo)

The loop is in Plasma's themed control itself:
`/usr/lib/qt6/qml/org/kde/plasma/components/ComboBox.qml:29`
(`implicitWidth: Math.max(implicitBackgroundWidth + …, implicitContentWidth + …)`).
Verified headless on this machine: it fires for a `PlasmaComponents.ComboBox` in
a `ColumnLayout` with `Layout.fillWidth`, with no layout at all, with an explicit
`implicitWidth` override (the loop then just moves to `implicitHeight`), with a
custom `contentItem`, and for the legacy `PC3.ComboBox` (same implementation).
Only plain `QtQuick.Controls.ComboBox` is loop-free. Plasma's own
`PanelConfiguration.qml` emits the identical warning for each of its combo boxes.
Decision: keep the themed control and live with the message.

**2. `QML <root type>: Created graphical object was not placed in the graphics scene.`**
(currently `QML SimpleKCM: …` at `configGeneral.qml:13:1` — note column 1, i.e.
the root element; it read `QML FormLayout: …` while the page root was a
`Kirigami.FormLayout`)

Qt emits this for any component whose *root* is a graphical item created without
a parent, which is exactly how Plasma's config dialog instantiates a category
page — so the message simply names whatever our page root type is. Plasma's own
config UI does the same (`AboutPlugin.qml:20:1`,
`ConfigurationShortcuts.qml:13:1`), and a headless `Kirigami.FormLayout` that
contains a plain `Item` child produces no `QML Item:` variant of the message — so
this is not caused by anything inside our page.
