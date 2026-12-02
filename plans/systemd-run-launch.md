# Plan: launch the Basalt server via `systemd-run --user` — survive plasmashell restarts

## Context

Milestone 7 (2026-12-01) documented the remaining defect: the widget starts the
server with `QProcess::startDetached` from inside the `plasma-plasmashell.service`
systemd user unit. The spawned process inherits that unit's cgroup, so any
`systemctl --user restart plasma-plasmashell.service` reaps it (verified:
pidfile goes stale, running server ends up external/unmanaged). README/plans/milestones.md
record this as "accepted" with Option 2 — a `systemd-run --user` transient unit —
as the documented fix. This plan implements Option 2.

Outcome: the widget-started server survives plasmashell restarts, plasmashell can
be restarted without killing the server, and the managed/unmanaged bookkeeping is
exactly the current UX (Stop button + hint when external).

## Key facts (verified 2026-12-01)

- plasmashell runs as systemd *user* service `plasma-plasmashell.service`
  (`Type=dbus`, `BusName=org.kde.plasmashell`, `Restart=on-failure`). Current live
  server (pid 69018/69043) is its child in its cgroup
  `/user.slice/user-1000.slice/user@1000.service/session.slice/plasma-plasmashell.service`.
- `systemd-run --user` exists (this machine: CachyOS/Arch, Qt 6.12). Transient
  services created with `--unit=` run in the **user** manager, in their own
  cgroup under the user root slice, and are **not** killed by plasmashell
  restarts.
- `systemd-run --user --unit=X --property=Type=exec ...` returns success only if
  the command line actually started (Type=simple would report success even if
  execve failed). Default: transient units with successful exit are unloaded
  immediately; failed units are kept in memory until reset-failed.
- Transient services are created with `Type=simple` by default; use
  `--service-type=exec` (or `--property=Type=exec`) so failure is caught.
- `systemctl --user stop <unit>` sends SIGTERM and waits `TimeoutStopSec=` before
  SIGKILL; we can set `--property=TimeoutStopSec=10s` to match the current 10 s
  grace + SIGKILL semantics.
- The Basalt run script
  (`/home/theely/Builds/basalt/run-inkling2.sh`) is self-contained:
  absolute paths, `exec "$ROOT/bin/basalt" serve --config "$CONFIG" "$@"`.
  No environment/working-dir dependencies beyond its own dir (we will still pass
  `--working-directory=<scriptDir>`).
- `basalt-server.service` is **not** currently active (`systemctl --user status`
  → could not be found).
- Current code: `src/basalttoggle.cpp` start() → `QProcess::startDetached` +
  pidfile; stop() → SIGTERM → SIGKILL after 10 s; liveness timer (2 s) + ctor
  re-detect from pidfile.

## Approach

Launch and manage the server as the transient user unit `basalt-server.service`:

- **Start**: `systemd-run --user --no-block --unit=basalt-server
  --description="Basalt LLM server"
  --property=Type=exec --property=TimeoutStopSec=10s
  --working-directory=<scriptDir> <scriptPath>`
  — the unit owns the server; `Type=exec` makes systemd-run fail fast if the
  script cannot be exec'd; `TimeoutStopSec=10s` matches the current 10 s/SIGKILL
  semantics. systemd-run returns success once the command is running (async).
- **Managed/running state** = ask the user manager whether `basalt-server.service`
  is active (`systemctl --user is-active basalt-server.service`). No pidfile for
  unit-managed servers; a 2 s liveness timer re-queries instead of kill(pid,0).
  **Decisions (2026-12-01):** unit-only + legacy fallback; stop via
  `systemctl --user stop`; no extra `--setenv` (script stays self-contained);
  liveness via systemctl query every 2 s.
- **Stop**: `systemctl --user stop basalt-server.service` (SIGTERM + 10 s timeout
  → automatic SIGKILL). Drop the manual kill/timer code for the unit path; the
  `action` string becomes e.g. "stopping (basalt-server.service)..." / "stopped".
  User confirmed: systemd is the Stop mechanism. Legacy (pidfile-fallback) stop
  keeps the current SIGTERM/SIGKILL path until the unit replaces it.
- **Legacy migration**: if the unit is *not* active but the pidfile exists and the
  pid is alive (e.g. the currently-running server, which was started the old way),
  keep it as a legacy-managed state (current pidfile + kill-based stop path),
  so Stop still works across the upgrade. On first stop via the legacy path,
  remove the pidfile as today. (Decision needed from user.)
- No change to the QML layer except that `BasaltToggle`'s public interface
  (`running` / `managed` / `action`, `start(scriptPath)` / `stop()`) stays the
  same, so main.qml and MetricsPoller.qml are untouched.

## Non-goals / constraints

- Do NOT start/stop the real Basalt server automatically during implementation or
  testing — only the user manually exercises Start/Stop. (House rule; the Basalt
  server is already live and serving.)
- Do not add `--setenv` passthrough (script must stay self-contained).
- No QML changes expected: `BasaltToggle`'s public interface is unchanged.

## Files to modify

- `src/basalttoggle.h` — drop pidfile state?, add unit-name constant + systemctl helpers
- `src/basalttoggle.cpp` — rework start/stop/liveness; keep legacy pidfile path as fallback
- `README.md` — replace "Restart plasmashell kills the widget-started server" callout with the new behavior; update install/restart notes
- `plans/milestones.md` — Milestone 7: mark Option 2 implemented (date, how verified)
- `HANDOFF.md` — append update section

## Reuse

- `QProcess::startDetached` and the pidfile helpers in basalttoggle.{h,cpp} are
  kept for the legacy path (minimal churn).
- `BasaltToggle` QML_ELEMENT interface unchanged (no QML changes needed).
- `tests/silk`/qml_probe approach for any QML-side smoke test (no new QML tests expected).

## Steps

- [x] Step 1: Rework `BasaltToggle`: unit-based start/stop, 2 s liveness query, legacy pidfile fallback
- [x] Step 2: Rebuild plugin + redeploy (`./install.sh`, no server restart)
- [x] Step 3: Verify (user): real start → server alive, plasmashell restart → server still alive; real stop → server gone, pidfile gone
- [x] Step 4: Docs (README/plans/milestones.md)

## Verification

- `./tests/poller_test.sh` and `./tests/panel_size_test.sh` still pass (QML unchanged).
- **Manual, with real server, by the user** (out of bounds for automated testing):
  Start → confirm `systemctl --user status basalt-server.service` shows active;
  restart plasmashell → server still alive (the actual bug fix); stop → unit
  deactivates, metrics endpoint dead; start/stop round-trip; the currently
  running legacy server (pid 69018) is detected as managed and can be stopped.
- Caveat: the C++ side has no unit tests (today's design relies on the user's
  manual pass); keep verification manual, per house rules.
