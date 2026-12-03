# Plan — Fix the functional bugs from the 2026-12-03 code review

Decisions confirmed with the user: keep `PlasmaComponents.ComboBox` and document the upstream
warning · require an absolute install path and validate it (no `~` expansion) · add a
unit-name test seam plus a new scripted `BasaltToggle` test · keep the single `action`
string with a reset-on-state-change policy.

## Context

The 2026-12-03 review found defects in three areas: the C++ lifecycle code (Start can wedge
itself permanently; validation messages are wrong), state reporting (an old error can be
displayed while the server is running), and the QML layer (a stray empty drop-down, a
folder-URL that breaks on `#`/`%`, a phantom layout row, an unusable documented path).
Two warning classes that looked like ours turned out to be Plasma's own — they get documented,
not worked around, with evidence recorded so nobody chases them again.

House rules respected: this work **never** starts/stops/kills the real Basalt server and the
implementer **never** restarts plasmashell. Both stay user-initiated (see Verification).

### Bug inventory + evidence

| # | Defect | Where | Verdict |
|---|---|---|---|
| F1 | Start is permanently broken once the transient unit is `failed` (crash, OOM, script exits non-zero — e.g. port 8080 already taken) | `src/basalttoggle.cpp:187-207` | ours, fix |
| F2 | Inverted run-script validation: `!isExecutable() && !exists()` | `src/basalttoggle.cpp:175` | ours, fix |
| F3 | `action` goes stale and can contradict reality; tooltip shows the literal `"idle"` | `basalttoggle.cpp:290`, `main.qml:57-59` | ours, fix |
| F4 | Popup "Run script" drop-down renders empty when there are no scripts | `main.qml:256` vs `:259` | ours, fix |
| F5 | `fileUrlToPath()` strips the scheme without percent-decoding | `configGeneral.qml:57-60` | ours, fix |
| F6 | `Item { id: proxy }` inside `Kirigami.FormLayout` costs a real 8 px blank row | `configGeneral.qml:18-20` | ours, fix (cosmetic) |
| F7 | Documented install path `~/Builds/basalt` is unusable — nothing expands `~`, and a relative path silently produces a bogus `--working-directory` | `docs/configuration.md:5`, `basalttoggle.cpp:180` | ours, fix by validation + docs |
| F8 | `QML ComboBox: Binding loop detected for property "implicitWidth"` (both drop-downs) | `main.qml:259`, `configGeneral.qml:102` | **upstream**, document |
| F9 | `QML FormLayout: Created graphical object was not placed in the graphics scene.` | `configGeneral.qml:8:1` | **not ours**, document |

Evidence for the two reclassifications (all reproducible headless on this machine):

- **F8 lives inside Plasma's themed combo.** `/usr/lib/qt6/qml/org/kde/plasma/components/ComboBox.qml:29`.
  The loop fires for *every* configuration tested: in a `ColumnLayout` with `Layout.fillWidth`,
  with no layout at all, with an explicit `implicitWidth` override (the loop merely moves to
  `implicitHeight`), with a custom `contentItem`, and for legacy `PC3.ComboBox` (same
  implementation). Only plain `QtQuick.Controls.ComboBox` is loop-free. Plasma's own
  `PanelConfiguration.qml` emits the identical warning for its 10 combo boxes (90 such
  warnings from Plasma's own code in plasmashell's journal over 5 days) → no local workaround
  exists, and we keep the themed control.
- **F9 is Plasma's config-dialog lifecycle, not the proxy Item.** The warning names the *root*
  element (`configGeneral.qml:8:1`, column 1 = the `Kirigami.FormLayout`); Qt emits it for any
  graphically-rooted component created parentless, and Plasma's own `AboutPlugin.qml:20:1` /
  `ConfigurationShortcuts.qml:13:1` do the same. A headless `Kirigami.FormLayout` root **with**
  an `Item` child proxy emits no `QML Item:` warning — F6 is therefore *not* the cause of F9.
- **F6 is real but cosmetic.** Headless `Kirigami.FormLayout`, two labelled rows: `Item` proxy →
  `implicitHeight=66`, rows at y=8/36; `QtObject` proxy or none → `implicitHeight=58`, y=0/28.
- **F1 verified on the live user manager** with a throwaway probe unit (never
  `basalt-server.service`): first `systemd-run --user --unit=X` → unit enters `failed`; second
  call with the same name → `Failed to start transient service unit: Unit X was already loaded
  or has a fragment file.` rc=1; `--replace` is **not** a `systemd-run` option;
  `systemctl --user reset-failed X` unloads the transient unit and the next `systemd-run` succeeds.

## Approach

### F1 — never let a `failed` unit block Start

`systemctl --user is-active` already prints `failed`; today `unitActive()` throws that away by
comparing to `"active"`.

1. Add `QString unitState() const` (the trimmed `is-active` output: `active` / `inactive` /
   `activating` / `deactivating` / `failed`) and reduce `unitActive()` to
   `unitState() == "active"` — all existing call sites keep working, no extra process per tick.
2. In `start()`, after the "already running" guards and before `systemd-run`, run
   `systemctl --user reset-failed <unit>` via the existing `execAsync()`, **ignore its result**,
   and launch `systemd-run` from that callback. `reset-failed` on an active/absent unit is a
   harmless no-op, so no branching is needed. Keep `m_startInFlight = true` across both
   processes so the liveness timer stays quiet for the whole sequence; `execAsync`'s 20 s
   watchdog already covers a hung `systemctl`.
3. Surface the failure instead of reporting a plain "stopped": when the observed state is
   `failed`, `action` becomes `exited unexpectedly (<unit> failed)` (see F3).

### F2 — say what is actually wrong with the run script

Replace the single inverted test in `start()` with ordered guards, each setting a distinct
`action` and returning before any process spawn: empty → `no run script configured`;
`!QFileInfo::exists` → `run script not found: <path>`; `!isFile` → `run script is not a file`;
`!isExecutable` → `run script is not executable: <path>`; `!scriptPath.startsWith('/')` →
`run script path must be absolute`; `!QFileInfo(scriptDir).isDir()` → `install path is not a
directory`. Compute `--working-directory` from `QFileInfo::absolutePath()` only after those pass.

### F3 — state changes always rewrite `action` (single string, per your choice)

Add `QString m_lastUnitState`. In `onLivenessCheck()`, when the observed unit state *changes*,
unconditionally set the canonical text for the new state (`running (…)`, `stopped (…)`,
`exited unexpectedly (…)`); an informational/error string is only allowed to persist while the
state is unchanged. QML side: `toolTipSubText` maps `action === "idle"` to `"Stopped"` so the
tooltip never reads `idle`, and the popup's hint line keeps showing genuine errors.

### F4 — hide the whole drop-down row when there is nothing to pick

Give the popup `ComboBox` the same condition its label already uses
(`popupScriptsModel.count > 0 || root.popupScriptName.length > 0`). No new nesting — the popup
stays a flat layout with anchor-positioned rows after the 2026-12-01 layout-engine crash; both
widgets keep their own `visible:` binding.

### F5 — decode the folder URL

`configGeneral.qml` → `fileUrlToPath()`: percent-decode rather than only stripping the scheme,
e.g. `decodeURIComponent(url.toString().replace(/^file:\/\/\//, "/"))`, leaving non-`file:` values
alone. Confirmed failure on this Qt 6.12: `QUrl::fromLocalFile("/home/x/build#1").toString()` →
`file:///home/x/build%231`, so the stored install path points at a directory that does not exist.
(Spaces and UTF-8 survive on this Qt version; `#` and `%` do not.)

### F6 — drop the proxy Item

Replace `Item { id: proxy; property string value: "" }` with a page-root
`property string runScriptValue: ""`, point `cfg_runScriptName` at it, and read/write that
property in `reconcileSelection()`. Removes the phantom 8 px row. Explicitly **not** presented
as a fix for F9.

### F7 — install path must be absolute, and say so

- `configGeneral.qml`: inline warning label under the field — "must be an absolute path"
  when the text is empty-but-edited/`~`-prefixed/relative, "directory not found" when the
  `FolderListModel` reports `status === FolderListModel.Error` for that folder. Warn only;
  do not attempt to gate *Apply* (Plasma's config dialog gives us no reliable hook, and
  Start is already gated in `main.qml`).
- `main.qml`: extend the existing hint so a non-absolute `installPath` reads
  "Install path must be an absolute path (no ~ or relative paths)."
- `basalttoggle.cpp`: the absolute-path + is-a-directory guards from F2 as the last line of
  defence.
- `docs/configuration.md`: replace the `~/Builds/basalt` example with `/home/you/Builds/basalt`
  and state the absolute-path requirement.

### F8 / F9 — document, don't work around

Add a "Known upstream QML warnings" section to `docs/testing.md` and update `AGENTS.md`'s lint
expectations with the exact messages, the upstream source line (`org/kde/plasma/components/
ComboBox.qml:29`), the `configGeneral.qml:8:1` root-element explanation, and the headless facts
above. Optional follow-up (not a code change): file the ComboBox implicitWidth loop on KDE
Bugzilla against `plasma-desktop` with the minimal reproduction from this plan.

## Files to modify

- `src/basalttoggle.h` — `unitState()`, `m_lastUnitState`, `unitName()` test seam
- `src/basalttoggle.cpp` — F1 (`reset-failed` chain, `failed` text), F2 (guards), F3 (action policy), F7 (path guards)
- `package/contents/ui/main.qml` — F3 (tooltip), F4 (drop-down visibility), F7 (hint text)
- `package/contents/ui/configGeneral.qml` — F5 (URL decode), F6 (root-property proxy), F7 (validation labels)
- `docs/testing.md`, `AGENTS.md` — expected-warning + lint baseline (replacing the stale `runScript` mentions)
- `docs/configuration.md` — F7 absolute-path rule and example
- new: `tests/toggle_test.sh`, `tests/toggle_test.cpp`

## Reuse

- `BasaltToggle::execAsync()` (`src/basalttoggle.cpp:32-48`) — already gives async completion +
  20 s watchdog + error text; the `reset-failed` pre-step rides on it, no new threading.
- The existing `systemctl --user is-active` query is upgraded in place — no added per-tick cost.
- `PlasmaComponents` / `FolderListModel` + the `onStatusChanged` → `Ready` reconcile pattern
  already in both `configGeneral.qml` and `main.qml` is reused for the F7 status check rather
  than adding a new `FileSystemModel`.
- Test harness pattern: `tests/qml_probe.cpp` + `tests/poller_test.sh` (hand-compiled binary,
  canned fixture, `ALL PASS (n checks)`, non-zero exit on failure, `trap` cleanup).

## Steps

- [x] Step 1 — `basalttoggle.{h,cpp}`: `unitState()` + `unitActive()` wrapper + `m_lastUnitState`
- [x] Step 2 — `basalttoggle.h`: `unitName()` honours `BASALT_WIDGET_UNIT`, defaulting to
      `basalt-server.service` (the test seam; also the primary safety isolation for Step 7)
- [x] Step 3 — `basalttoggle.cpp`: F2/F7 validation guards with distinct messages
- [x] Step 4 — `basalttoggle.cpp`: `reset-failed` → `systemd-run` chain + `failed` action text (F1)
- [x] Step 5 — `basalttoggle.cpp`: reset `action` on unit-state change (F3)
- [x] Step 6 — `main.qml`: `"idle"` → `"Stopped"` in the tooltip; drop-down `visible` (F4);
      absolute-path hint (F7)
- [x] Step 7 — `configGeneral.qml`: percent-decoding `fileUrlToPath()` (F5); root-property proxy
      (F6); install-path validation labels (F7)
- [x] Step 8 — `tests/toggle_test.{sh,cpp}` (details below): F1 regression + every F2/F7 message
- [x] Step 9 — docs: F8/F9 known-warnings baseline, lint expectations, absolute-path rule
- [x] Step 10 — `./install.sh`, then the user-side verification pass

### New test: `tests/toggle_test.sh` + `tests/toggle_test.cpp`

Compiled the same way as the existing probes, with moc from its actual location (it is **not**
on `PATH`, and not at `/usr/lib/qt6/bin/moc` or `libexec/moc` — it is `/usr/lib/qt6/moc`; the
moc "Potential QML registration macro" note when parsing the header alone is expected noise):

```sh
/usr/lib/qt6/moc src/basalttoggle.h -o "$OUT/moc_basalttoggle.cpp"
c++ -fPIC -O0 -std=c++17 -Isrc $(pkg-config --cflags Qt6Qml Qt6Core) \
    tests/toggle_test.cpp "$OUT/moc_basalttoggle.cpp" src/basalttoggle.cpp \
    -o "$OUT/toggle_test" $(pkg-config --libs Qt6Qml Qt6Core)
```

Isolation contract (non-negotiable — a bare run of this binary talks to the **real** user
manager; verified: an unguarded probe printed
`already running (basalt-server.service)` against your live server):

- `BASALT_WIDGET_UNIT=basalt-review-test.service` → the real unit name is never used
- `PATH="$OUT/fakebin:$PATH"` with fake `systemctl` / `systemd-run` shell scripts that read/write
  a state file in `$STATE_DIR` and append every invocation to a call log
- `HOME="$OUT/home"` → the legacy pidfile path is isolated
- the test asserts the call log is non-empty (fails loudly if the fakes were bypassed)

Checks: start → `started` and fake state `active`; force state to `failed`, wait one 2 s liveness
tick → `running == false` and `action` says `exited unexpectedly`; **start again → the call log
shows `reset-failed` before `systemd-run` and ends `active`** (the F1 regression); stop → fake
`systemctl --user stop` invoked, `action` `stopped`; then each F2/F7 message
(`""`, missing file, non-file, non-executable file, relative path, missing install dir). Runtime
~8 s, dominated by the 2 s liveness interval — acceptable next to `poller_test.sh`'s 2.5 s.

## Verification

Automated (no Plasma, no Basalt server, no plasmashell restart):

```sh
./tests/toggle_test.sh        # new: F1 regression + F2/F7 messages
./tests/poller_test.sh        # must stay ALL PASS (20 checks)
./tests/panel_size_test.sh    # must stay ALL PASS (10 checks)
/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml -I ~/.local/lib64/qml \
    package/contents/ui/main.qml package/contents/ui/CompactRepresentation.qml \
    package/contents/ui/MetricsPoller.qml package/contents/ui/configGeneral.qml \
    package/contents/config/config.qml
```
Expected lint output after the change: `installPath` / `runScriptName` / `port`
`missing-property` on the KConfig map, and `unqualified` notes only — no new categories.

Live/desktop checks — **user runs these**, the implementer does not:

- [x] `./install.sh` && `systemctl --user restart plasma-plasmashell.service`
- [x] Config dialog: no phantom row above *Install path*; a folder containing `#` (and one with a
      space) round-trips correctly and the drop-down lists `run-*.sh`; typing `~/x` or `Builds/x`
      shows the validation warning
- [x] Popup with no install path / no `run-*.sh`: no stray empty drop-down
- [x] `journalctl --user -u plasma-plasmashell.service --since today` shows nothing beyond the
      documented F8/F9 baseline
- [x] Optional, user-initiated only: one Start/Stop round-trip to eyeball the new state texts
      (`systemctl --user show basalt-server.service -p LoadState,ActiveState` before/after)
