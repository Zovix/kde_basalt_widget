# Architecture

Plasma 6 plasmoid (`package/`, QML) + a small C++ QML module (`src/`).

| piece | responsibility |
|---|---|
| `src/basalttoggle.{h,cpp}` | C++ `BasaltToggle` (QML_ELEMENT): launch the run script via `systemd-run --user` (transient unit `basalt-server.service`, survives plasmashell restarts), `systemctl --user stop` on Stop (SIGTERM, 10 s grace, automatic SIGKILL), expose `running` / `managed` / `action`. Pidfile only kept as a legacy fallback for pre-2026-12-01 servers. State comes from `unitState()` (the raw `systemctl --user is-active` string, including `failed`); Start clears a stale `failed` unit with `systemctl --user reset-failed` first, because systemd-run refuses an already-loaded unit name; `action` is rewritten on every observed unit-state change so an error cannot outlive its cause. `BASALT_WIDGET_UNIT` overrides the unit name for `tests/toggle_test.sh`. |
| `package/contents/ui/MetricsPoller.qml` | polls `GET http://127.0.0.1:<port>/metrics` every 2 s and turns the JSON into display strings. Pure QML, unit-tested. |
| `package/contents/ui/main.qml` | `PlasmoidItem`: `compactRepresentation` (panel) + `fullRepresentation` (popup/desktop). |
| `package/contents/ui/TooltipContent.qml` | Hover-tooltip card, instantiated as `Plasmoid.toolTipItem` in `main.qml` (setting it also replaces the built-in metadata tooltip): status card (dot + model, status, prefill/decode/queued, `Basalt <version> · ctx <n>` footer) when serving, compact down card (state + error) otherwise. Fixed layout, no config. |
| `package/contents/config/*`, `ui/configGeneral.qml` | settings: `installPath`, `runScriptName` (default run script), `port`. The page roots in `KCM.SimpleKCM` (padded, scrollable) with an `Item` wrapper for the insets: a bare `Kirigami.FormLayout` has no margin/padding properties, so it would paint flush against the dialog's title bar. |

Only a server the widget itself started is ever signalled (`managed`). A server
started outside the widget is reported as such and its Stop button is disabled.

## C++ QML module notes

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

## QML notes (post-crash)

The **full representation avoids nested `ColumnLayout`/`RowLayout` and
`Repeater` delegates** on purpose. The nested-layout + Repeater pattern
segfaulted Qt's layout engine (`QGridLayoutEngine` →
`qmlAttachedPropertiesObject`) when the popup expanded, crashing plasmashell
(2026-12-01). The popup is now a flat single-level `ColumnLayout` with
anchor-positioned rows and static rows toggled via `visible:`: full-width
metric chips in the Advanced Weather Widget's visual language (rounded rect,
`textColor` @ 6 %, 36 px tall, dim label left / bold value right) — Prefill /
Decode, plus Queued when > 0 and Slots when more than one exists; then a
request group (live Prompt/Generated/Elapsed while generating, otherwise the
newest request's TTFT/Cache-hit/Output plus Draft-acc/Draft-len speculative
stats when reported), a quiet stats line ("Best <prefill> / <decode> ·
<n> requests") between two dividers above the run-script selector, Start/Stop,
and a quiet engine footer ("Basalt <version> · <quant> · ctx <n>").
