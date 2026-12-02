# Tests and lint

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
