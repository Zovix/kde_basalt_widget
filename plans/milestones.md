# Milestones — Basalt LLM Widget (Plasma 6)

Overall goal: a Plasma 6 desktop widget that toggles the local Basalt LLM
Inference Engine (started via `~/Builds/basalt/run-inkling2.sh`, port 8080)
and reports (a) an indicator dot, (b) the model being served, (c) light
prefill/decode metrics.

## Milestone 1 — Discover the stack and agree on the architecture ✅ DONE

- Researched Plasma 6 widget stack: QML (`PlasmoidItem`, `org.kde.plasma.plasmoid`),
  JSON metadata with `X-Plasma-API-Minimum-Version: "6.0"`, `package/` layout.
- Verified the Basalt repo (`~/Builds/basalt/`): run scripts use
  `exec bin/basalt serve --config <config>`; server serves metrics on port 8080
  at `GET /metrics` (JSON if `Accept: application/json`, Prometheus text
  otherwise). Fields used: `engine.model`, `live.{state,tok_s,prefill_tok_s_mean,
  phase,queued}`, `requests[]` (newest first: `decode_tok_s`, `prompt_tokens`,
  `reused`, `prompt_ms`), `hardware`. Re-verified live (read-only) on 2026-11-30.
- Key product decisions (with the user):
  - Toggle = actually start/stop the server via PID tracking (NOT sleep/wake).
  - Architecture = QML UI + C++ backend owning the process lifecycle.
  - Metrics source = `GET /metrics` (not the engine log file).
  - Default run script = `~/Builds/basalt/run-inkling2.sh`.
  - CRITICAL constraint: **during development/testing the Basalt server must NOT
    be started or stopped** — it is already running and serving. Only read-only
    polling is allowed. (Respected throughout, including the later sessions.)

## Milestone 2 — Build the widget skeleton and plugin ✅ DONE

Project structure (`/home/theely/Projects/kde_basalt_widget/`):

- `package/` — the Plasma 6 plasmoid package (id `org.kde.basaltwidget`):
  - `metadata.json` — Plasma 6 metadata (no `ServiceTypes` needed in Plasma 6;
    checked against a working third-party Plasma 6 plasmoid).
  - `contents/ui/main.qml` — `PlasmoidItem` with **`compactRepresentation`**
    (dot + model + decode rate, click toggles the popup) and
    **`fullRepresentation`** (dot + model + status, prefill/decode/queued,
    Start/Stop button, "started outside the widget" hint).
  - `contents/ui/MetricsPoller.qml` — polling + JSON→display mapping.
  - `contents/config/main.xml` + `config.qml` + `ui/configGeneral.qml` —
    `runScript` (default inkling2 script), `port` (default 8080).
- `src/basalttoggle.{h,cpp}` — C++ `BasaltToggle` (`QML_ELEMENT`; `running`,
  `managed`, `action`; `start(scriptPath)`, `stop()`).
- `CMakeLists.txt` — `qt_add_qml_module` (backing + plugin), install rules via
  `qt_query_qml_module`.
- `install.sh` — build → install plugin to `~/.local/lib64/qml/<uri>/` → copy
  plasmoid to `~/.local/share/plasma/plasmoids/org.kde.basaltwidget/` → write
  `~/.config/plasma-workspace/env/basalt-widget.sh` exporting `QML_IMPORT_PATH`.
- `tests/` — `poller_test.qml` + `poller_test.sh` + `qml_probe.cpp` (tiny QML
  runner; the `qml` CLI hangs on this machine).
- `README.md`, `.gitignore`.

C++ plugin design:

- `start()`: `QProcess::startDetached` of the run script (which `exec`s the
  server, so the spawned process IS the server), PID recorded in
  `~/.cache/plasma-basalt-widget/pid`, owns only servers it started (`managed`).
  Idempotent: respects an existing pidfile/pid.
- `stop()`: SIGTERM to the recorded PID (10 s grace, then SIGKILL), pidfile removed.
- Liveness timer keeps `running`/`managed` honest if the server dies externally;
  state is re-detected from the pidfile when the object is recreated.

## Milestone 3 — Verify ✅ DONE

- Plugin builds cleanly; `basalttoggle_qmltyperegistrations.cpp` now contains
  `qmlRegisterTypesAndRevisions<BasaltToggle>` + `qmlRegisterModule` + the
  `QQmlModuleRegistration` static object.
- Module loads in a bare `QQmlEngine` from the *installed* layout
  (`<prefix>/lib64/qml/org/kde/basaltwidget/`) and also purely via
  `QML_IMPORT_PATH` (the mechanism `install.sh` relies on). Verified with a
  probe that instantiates `BasaltToggle` and lists its QML properties.
- Lifecycle verified with a **dummy** run script under an isolated `HOME`
  (`start` → running/managed/pidfile; `stop` → SIGTERM, `stopped`, pidfile gone;
  no stray processes; the real Basalt server untouched).
- `./tests/poller_test.sh` → ALL PASS (20 checks): `formatRate`, live
  `live.tok_s`/`live.prefill_tok_s_mean` mapping, idle fallback to
  `requests[0]` rates, `{}` tolerance, reachable-vs-dead-port behaviour.
- `/metrics` JSON shape re-verified against the live server (read-only).
- `qmllint` clean for `MetricsPoller.qml` / `configGeneral.qml` / `config.qml`;
  `main.qml` only reports the expected KConfig `missing-property` notes and
  style-level `unqualified` notes.

## Milestone 4 — Install into Plasma and test the widget ✅ VERIFIED ISOLATED (widget placed 2026-12-01)

The old "module is not installed" blocker is gone (see Milestone 5). Verified on
2026-11-30 **without touching the user's session**:

- Plasmoid staged in `/tmp/.../xdg/plasma/plasmoids/org.kde.basaltwidget` picked
  up via `XDG_DATA_DIRS`, plugin via `QML_IMPORT_PATH`, run with Plasma's own
  windowed shell: `plasmawindowed --smoke-test org.kde.basaltwidget` → exit 0.
  Negative control (no `QML_IMPORT_PATH`) → exit 1, so exit 0 is meaningful.
- A 7 s real run produced `GET /metrics` polls every 2 s against a local fake
  listener → the QML really instantiated and its timer runs inside Plasma.
- Status of the user-side install: `./install.sh` **has been run** (plugin in
  `~/.local/lib64/qml/org/kde/basaltwidget/`, plasmoid in
  `~/.local/share/plasma/plasmoids/`, `QML_IMPORT_PATH` exported via
  `~/.config/environment.d/` + `~/.config/plasma-workspace/env/`), plasmashell is
  running with that variable in its environment. The widget itself is **not yet
  placed** (no `org.kde.basaltwidget` entry in
  `~/.config/plasma-org.kde.plasma.desktop-appletsrc`) — the user still needs to
  add it via *Add Widgets…* and eyeball the visuals.

## Milestone 5 — Fix "module org.kde.basaltwidget is not installed" ✅ ROOT CAUSE FOUND AND FIXED

Previous sessions chased this as an environment/loader mystery. It was two
ordinary build-configuration mistakes:

1. **`BasaltToggle` had no `QML_ELEMENT`.** With zero exported types,
   qmltyperegistrar generated nothing: the `.qmltypes` was an empty `Module {}`
   and — the part that actually breaks the import — the generated
   `*_qmltyperegistrations.cpp` (which contains the
   `static const QQmlModuleRegistration <uri>(...)` object that makes the engine
   recognise the URI) was never created. `import org.kde.basaltwidget` therefore
   reported the module as not installed, no matter what the `qmldir` said.
2. **`src/` was not an include dir.** The generated registrations file includes
   type headers by basename (`#include <basalttoggle.h>`); without
   `target_include_directories(basalttoggle PRIVATE src)` it compiles to
   "type not declared" (or, with `__has_include`, silently registers nothing).

Also dead-ended detours, now ruled out and worth not repeating:

- Hand-writing `void qml_register_types_org_kde_basaltwidget()` does nothing:
  Qt's engine does not look that symbol up by name; the `QQmlModuleRegistration`
  static object does the work. (`extern "C"` on it changes nothing either.)
- `NO_GENERATE_QMLTYPES`, `qmldir` variants (`linktarget`/`optional`/`classname`/
  `typeinfo`/`prefer`), hand-rolled single-`.so` modules: irrelevant to the bug.
- `QPluginLoader` loading the plugin `.so` proves nothing about QML import.
- Pointing the import path at the CMake **build dir** can never work: the engine
  needs `<importpath>/org/kde/basaltwidget/qmldir` (URI-mirroring), while the
  build tree keeps `qmldir` at the top level. Use an install prefix / staging dir.
- `qml`/`qml6` CLI on this machine hangs (even with a display available) — use a
  ~25-line `QQmlApplicationEngine` runner instead (now committed as
  `tests/qml_probe.cpp`). Qt's own message output is also swallowed here, so the
  runner installs `qInstallMessageHandler`.

Secondary bug found while verifying Milestone 4: `main.qml` put its layout
directly inside `PlasmoidItem`, which renders **nothing** in Plasma 6 — the
content has to be assigned to `compactRepresentation` / `fullRepresentation`.
Fixed (plus `ToolTip` → unresolvable type, `Kirigami.Units.fontMetrics`
(non-existent in this Kirigami) → `Kirigami.Theme.defaultFont/smallFont`,
hard-coded colours → `Kirigami.Theme.textColor`, layout-managed `width/height`
→ `Layout.preferredWidth/Height`).

## Known gaps / pending work (updated 2026-12-01)

Recorded by the 2026-12-01 review pass; in priority order. Nothing on this list
is blocking — the widget is working and verified.

1. ~~Cosmetic QML warning in the journal~~ — **FIXED 2026-12-01 (v2)**.
   The original fix was incomplete: `compactRepresentation` is a
   `QQmlComponent`, not the item, so `.implicitWidth` on it is always
   `undefined` (the warning reappeared at `panelWidth`/`panelHeight` lines).
   The real source is the readonly `compactRepresentationItem`:
   `main.qml` now derives `panelWidth`/`panelHeight` from it (literal
   defaults `200`/`40` while it is still null) and binds
   `implicitWidth/Height` and `switchWidth/Height` to those. Verified by the
   live install — see below.
2. ~~Config dialog never opened post-popup-rewrite~~ — **FIXED 2026-12-01**.
   Both verified visually by the user on the live applet: the *Configure*
   dialog renders (General category, default `runScript`, port 8080, both hints,
   OK/Apply/Cancel) and the full popup renders cleanly at 298×120 — no clipping,
   no size bump needed. The popup-size drift is reconciled: the live appletsrc
   holds `popupWidth=298, popupHeight=120` (applet 127, container 23) and
   HANDOFF.md records the same values.
3. ~~No git repo~~ — **FIXED 2026-12-01**: the repo is now a git repo, with the
   initial commit in `master`.
4. **Optional polish** — ~~real icon~~ **DONE 2026-12-01** (`package/contents/images/icon.svg`, installed into the user icon theme via install.sh, referenced from `metadata.json` by `Icon: org.kde.basaltwidget`; KDE K inside the Basalt hexagon ring). ~~plasmawindowed --smoke-test re-run~~ **DONE 2026-12-01**, with honest caveats: it exits 0 (widget instantiates, no crash on load) and the window shows/closes as designed. But the exit code is NOT conclusive: the negative control (missing module, even a garbage applet ID) also exits 0 with no output, and the 250 ms warning-detection window does not surface the ~37 QML warnings in main.qml. Treat the result as "no crash on load", not "clean load". The authoritative verification is the live widget: repeated clicks, no more crashes. Remaining optional polish: version bump beyond 0.1.0. **i18n is deliberately deferred** (decided 2026-12-01): the widget is English-only, single-user, and the full pipeline (pot/lrelease, locale install rules, metadata per-language keys, C++ status-string translation) is not worth the up-front cost yet. Revisit when the widget gains a wider audience.
5. ~~Lint pass~~ — **DONE 2026-12-01**. `qmllint` ships in
   `qt6-declarative` (`/usr/lib/qt6/bin/qmllint`, not on PATH). Manual run is
   clean: `CompactRepresentation.qml` and `MetricsPoller.qml` produce zero
   warnings; `main.qml` reports only the two expected categories — 2
   `missing-property` on the KConfig map (`runScript`/`port`) and ~35
   `unqualified` on IDs used from outer scopes inside nested components.
   `pragma ComponentBehavior: Bound` would silence the `unqualified` notes —
   deliberately left alone for now. Functional logic is covered by
   `tests/poller_test.sh` (20 checks) and `tests/panel_size_test.sh` (10 checks).

## Milestone 6 — Panel layout: widget overlapped its neighbour ✅ FIXED (verified on the live panel)

Symptom (user screenshots): the panel slot was narrow and the model name painted
over the plasmoid to the left.

Cause: Plasma 6 lays panel items out **inside a Layout**, and the layout only
takes `Layout.preferredWidth`/`Height` as its baseline — `implicitWidth` alone is
not enough, so the item got a small slot while painting ~200 px of text. (The
installed third-party weather widget documents the same trap in
`CompactView.qml`: a `-1`/absent preferredWidth means Plasma "can end up granting
this widget almost nothing … and the widget's content effectively disappears".)

Fix — `package/contents/ui/CompactRepresentation.qml` (new, extracted so it is
unit-testable):
- `Layout.preferredWidth: implicitWidth`, `Layout.preferredHeight: implicitHeight`,
  `Layout.minimumWidth/Height`, `Layout.fillWidth: false`, all derived from the
  same constants as the implicit sizes;
- label width hard-capped at `Kirigami.Units.gridUnit * 8` with `Text.ElideRight`,
  so the requested width no longer depends on how long the served model name is
  (full name moved to the tooltip);
- content row is **left-anchored** (`x: hMargin`, not `anchors.centerIn`), so any
  future shortfall runs off to the right instead of over the left neighbour;
- `main.qml` now also mirrors `implicitWidth/Height` and `switchWidth/switchHeight`
  from the representation.

Guarded by `./tests/panel_size_test.sh` (10 checks; short label → 116 px, absurdly
long label → capped 164 px, content always inside the requested slot, height ≤ 64 px).
Verified on the real panel: Basalt + weather widget sit side by side, no overlap.

## Milestone 7 — Start button silently did nothing; plasmashell restart kills the widget-started server ✅ DIAGNOSED; restart behavior FIXED same day by Option 2

Two real defects found on 2026-12-01, both in the live plasmoid:

**A. `id: toggle` silently broke Start.** In `main.qml` the `BasaltToggle`
instance used `id: toggle`; inside the plasmoid scope `toggle` resolved to a
JS function, so `toggle.start(root.runScript)` threw
`Property 'start' of object function() { [native code] } is not a function`
— silently (Qt messages are swallowed in this session). Clicking Start did
nothing: no error hint, no pidfile, no server. Fix: rename the id to
`basaltToggle`. After the fix the full trace was visible in
`~/.cache/plasma-basalt-widget/debug.log` (start → startDetached OK →
pidfile written), the server came up and the widget showed the managed
state. All debug instrumentation was removed before committing this.

**B. Restarting plasmashell kills the widget-started server (accepted).**
The widget starts the server with `QProcess::startDetached` from inside
plasmashell. plasmashell runs as the systemd **user service**
`plasma-plasmashell.service`; the spawned process inherits that service's
cgroup, and systemd reaps the whole cgroup when the service is restarted —
so a widget-launched server dies on any `systemctl --user restart
plasma-plasmashell.service`. Vector confirmed: pidfile held a dead pid
after a restart, and the running server was externally managed.

**Option considered and rejected for now (Option 2): launch via
`systemd-run --user --unit=basalt-server`.** A small transient user unit
belongs to a different cgroup and would survive plasmashell restarts. The
trade-offs are: the widget would no longer own the pid (a systemd unit
unit-file/`systemctl --user stop` model is heavier than a pidfile), the
managed/unmanaged bookkeeping changes, and the run-script path needs to be
frozen at unit-creation time. Accepted instead: on plasmashell restart the
server is treated as external and the widget can start it again — documented
in README.md ("Restart plasmashell kills a widget-started server"). A
`setsid`/`nohup` escape hatch does not help: setsid does not move the
process out of the systemd cgroup, so systemd still reaps it on restart.

**Superseded the same day.** Option 2 was implemented and verified on
2026-12-01 (see the Option 2 section below): the rejected trade-offs turned
out to be manageable, and the widget now launches the server as the transient
user unit `basalt-server.service`, which **does** survive plasmashell
restarts. The pidfile fallback below remains for servers started before
this change.

The widget-managed state after a restart is correct: the constructor
re-detects the server from the pidfile (if its pid is alive it is treated
as widget-managed and the popup shows a managed "Stop server" button), and
polling/metrics agree with it. If the pidfile is stale, the dead pid is
ignored and the popup shows the "started outside the widget" hint with
Stop disabled — the server is then reported as external.

## Option 2 — systemd-run launch (2026-12-01, implemented)

The fix landed 2026-12-01 in `src/basalttoggle.{h,cpp}` (plugin rebuilt and
redeployed the same day):

- **Start**: `systemd-run --user --unit=basalt-server --description="Basalt
  LLM server" --property=Type=exec --property=TimeoutStopSec=10s
  --expand-environment=no --working-directory=<scriptDir> <scriptPath>`.
  The unit owns the server; `Type=exec` makes systemd-run return success only
  if the command actually started (the default `Type=simple` would report
  success at fork time). `TimeoutStopSec=10s` keeps the 10 s grace+SIGKILL
  semantics. Deliberately **no** `--no-block`: it would return before start-up
  verification and defeat the fail-fast detection above.
- **Stop**: `systemctl --user stop basalt-server.service` (SIGTERM → 10 s
  grace → automatic SIGKILL). Managed/running state is read from the unit
  (`systemctl --user is-active`), not the pidfile. A 2 s liveness timer
  re-queries the unit (same cadence as the old `kill(pid,0)` poll).
- **Legacy fallback**: servers started before this change (detached subprocess,
  pidfile) are kept managed via the pidfile + kill-based stop until they exit;
  the pidfile is only read, never written, by the unit path.
- QML layer unchanged: `BasaltToggle` keeps `running` / `managed` / `action` /
  `start(scriptPath)` / `stop()`.

Server survives plasmashell restarts (the actual target of Option 2).
**Verified 2026-12-01 by the user**: Start → unit active in the user manager
→ plasmashell restart → server still alive (same invocation/Main PID) →
Stop → endpoint quiet. Note: the first deployment dropped `--user` from the
`systemd-run` args (along with the deliberate `--no-block` removal), creating
a root-owned unit in the system manager; this was found in verification and
fixed in `src/basalttoggle.cpp` before it shipped.

## Milestone 8 — 2026-12-03 review fixes: lifecycle robustness + QML polish ✅ DONE

Executed from `plans/fix-functional-bugs.md`. All fixes are covered by
`./tests/toggle_test.sh` (new, 27 checks) plus the two existing suites.

- **F1 Start was permanently wedged after an abnormal server exit.** A transient
  unit left in `failed` state (crash, OOM, or a script exiting non-zero — e.g.
  the port already taken) made `systemd-run --user --unit=basalt-server.service`
  refuse with "Unit … was already loaded or has a fragment file" until someone
  ran `systemctl --user reset-failed` by hand (`--replace` is a systemctl option,
  not a systemd-run one). Verified against a throwaway probe unit, never
  `basalt-server.service`. Fix: `unitActive()` → `unitState()` (keeps the
  `failed` information `is-active` already returned) and a `reset-failed`
  pre-step before every `systemd-run`; a `failed` unit is now reported as
  "exited unexpectedly (…)" instead of plain "stopped".
- **F2 Inverted validation** (`!isExecutable() && !exists()` only ever caught a
  missing file) replaced by ordered guards with distinct messages: not
  configured / must be absolute / not found / not a file / not executable /
  install path is not a directory.
- **F3 Stale status.** `action` is now rewritten whenever the observed unit
  state changes, so an old `error: …` can no longer be displayed while the
  server is running; the tooltip says "Stopped" instead of the raw "idle".
- **F4** the popup run-script drop-down is hidden when there is nothing to pick
  (its label already was; the combo box was not).
- **F5** `fileUrlToPath()` percent-decodes the picked folder (a directory named
  `build#1` used to be stored as `build%231`, i.e. a path that does not exist).
- **F6** the config page's `Item { id: proxy }` value-holder is now a page-root
  property: the Item was laid out as an extra empty form row (+8 px).
- **F7 install path must be absolute.** `docs/configuration.md` recommended
  `~/Builds/basalt`, which nothing expands. The config dialog now flags
  `~`/relative paths inline, the popup says so, and C++ refuses them.
- **F8/F9 not ours.** The `ComboBox` implicitWidth binding loop is inside
  Plasma's own themed control and the "not placed in the graphics scene" warning
  is Plasma's config-dialog lifecycle; both are documented with evidence in
  `docs/testing.md` so nobody chases them again.
- **New, found while testing:** `FolderListModel` silently falls back to the
  process' current directory when its `folder` is empty/unresolvable (it reports
  `Ready` and lists the CWD, and `FolderListModel.Error` is not exposed to QML),
  so both script listings are gated on an absolute install path and their combo
  boxes keep a null model otherwise. Recorded in `AGENTS.md`.
- **Test seam:** `BASALT_WIDGET_UNIT` overrides the unit name so the lifecycle
  can be driven against fake `systemctl`/`systemd-run` binaries; the test asserts
  the real unit name never appears in the call log. `moc` lives at
  `/usr/lib/qt6/moc` on this machine.

Known gaps: `CHANGELOG.md` / `metadata.json` / `CMakeLists.txt` still need the
version bump for these fixes, and the `ComboBox` loop could be reported upstream
(minimal repro is in `docs/testing.md`).

### Follow-up (2026-12-03, after the live config-dialog check)

The user's screenshot of *Basalt LLM Widget Settings* showed the form flush
against the title bar (and the bottom hint flush at the other end). Root cause:
a `Kirigami.FormLayout` root cannot provide padding — it has no `padding` or
`*Margin` property at all, and `Layout.topMargin` on it is inert because
`Kirigami.ScrollablePage` puts children in a plain `Item`. Removing the old
`Item` proxy in F6 had also removed the accidental 8 px it contributed.

Fix: root the page in `KCM.SimpleKCM` (`org.kde.kcmutils`; the root KDE documents
for a settings page, and what the locally installed weather/simplekickoff
plasmoids use) and put the insets on an `Item` wrapper with `anchors.fill` +
`anchors.topMargin = gridUnit`, sides/bottom `largeSpacing`. Measured headless:
first content row moved from y=0 to y=24. `SimpleKCM`'s own `topPadding` is
bound internally and cannot be overridden from the instance; its 6 px Breeze
margin is included in those 24. Side effect: `configGeneral.qml` now lints
completely clean (calls into the page root are qualified).
