# Changelog

All notable changes to this project are documented in this file.

## v0.4.1 — 2026-12-05

### Added

- **Open-web button** in the popup header (top-right, while the server is
  reachable): a Breeze `external-link-symbolic` button with a hover tooltip
  that opens Basalt's local web interface (`http://127.0.0.1:<port>/`) in the
  default browser.

## v0.4.0 — 2026-12-05

### Added

- **Rich hover tooltip** (`TooltipContent.qml`, via `Plasmoid.toolTipItem`):
  status card with model, status line, Prefill/Decode rows, Queued row when
  busy, a quiet "Basalt <version> · ctx <n>" footer, and a compact down card
  with the last error.
- **Popup rework**: full-width metric chips in the Advanced Weather Widget's
  visual language (rounded, dim label left / bold value right). Chips: Prefill
  / Decode, Queued when > 0, Slots when more than one exists, plus a request
  group — live Prompt/Generated/Elapsed while generating, otherwise the newest
  request's TTFT/Cache-hit/Output and Draft-acc/Draft-len speculative stats.
  A quiet stats line ("Best <prefill> / <decode> · <n> requests") sits between
  dividers above the run-script selector.
- **MetricsPoller**: parses quantisation tag, live token/elapsed stats, slot
  occupancy, last-request TTFT/hit-rate/output, speculative-decode quality,
  all-time bests, and history size — all with safe fallbacks.
- `LICENSE` file (GPL-2.0-or-later); `KPlugin.License` set accordingly.

### Changed

- **About/metadata**: author is now Zovix; Website links to the GitHub repo.
- Version bumped to 0.4.0.

## v0.3.1 — 2026-12-03

### Changed

- **Build:** `CMakeLists.txt` no longer declares its own version — it reads
  `package/metadata.json` → `KPlugin.Version` for `project(... VERSION ...)`, so
  the manifest is the single source of truth. A missing or non-`x.y.z` value now
  fails configure with a fatal error.

## v0.3.0 — 2026-12-03

### Fixed

- **Start no longer wedges itself after the server dies.** A transient unit left
  in `failed` state (crash, OOM kill, or a run script exiting non-zero — e.g.
  when the port is already taken) made `systemd-run` refuse that unit name
  forever (`Unit basalt-server.service was already loaded or has a fragment
  file`) until `systemctl --user reset-failed` was run by hand. Start now clears
  the stale unit first, and a `failed` unit is reported as *exited unexpectedly*
  instead of a plain *stopped*.
- **Run-script validation says what is actually wrong.** The old test only ever
  caught a missing file, so a non-executable script reached `systemd-run` and
  failed with a raw bus message. Distinct messages now: no run script configured
  / path must be absolute / not found / is not a file / is not executable /
  install path is not a directory.
- **Status text can no longer contradict reality.** `action` used to persist an
  old `error: …` indefinitely, including while the server was running; it is now
  rewritten whenever the observed unit state changes. The tooltip shows
  *Stopped* instead of the literal `idle`.
- **Install path must be absolute.** Nothing expands `~` and a relative path was
  resolved against plasmashell's own working directory. The config dialog flags
  it inline, the popup says so, and Start refuses it.
- **Folder picker round-trip.** A picked directory was stored with its URL still
  percent-encoded, so a folder named e.g. `build#1` became `build%231` — a path
  that does not exist.
- **Config dialog padding.** The form painted flush against the dialog's title
  bar; `Kirigami.FormLayout` has no margin or padding properties, so the page now
  roots in a padded, scrollable page (see *Changed*).
- **No stray empty drop-down** in the popup when there is no install path or no
  `run-*.sh` in it (its label was already hidden; the drop-down was not).
- **Script listings no longer leak the wrong directory.** `FolderListModel`
  silently falls back to the process' current directory when its folder is empty
  or unresolvable, so the listings and drop-downs are now gated on an absolute
  install path.

### Added

- `tests/toggle_test.sh` (27 checks): drives the real `BasaltToggle` lifecycle
  against fake `systemctl` / `systemd-run` binaries, asserting that the real
  `basalt-server.service` is never named. `BASALT_WIDGET_UNIT` overrides the
  unit name as a test seam.
- Documentation of two QML warnings that are Plasma's own, not ours, with the
  headless evidence: `docs/testing.md` (*Known upstream QML warnings*).

### Changed

- The configuration page roots in `KCM.SimpleKCM`, which adds a runtime
  dependency on `org.kde.kcmutils` (ships with Plasma 6) and makes the page
  scrollable when the window is shorter than the form.
- `unitActive()` became `unitState()`, keeping the `failed` state that
  `systemctl --user is-active` already reported.
- `configGeneral.qml` now lints clean.

## v0.2.0 — 2026-12-02

### Added

- **Install path + run-script drop-down configuration.** The widget is now
  configured with an install path (directory) instead of a free-text run
  script. The config dialog shows a text field with a folder picker and a
  drop-down listing all `run-*.sh` files found in that directory.
- **Popup run-script selector.** The widget popup now has a drop-down above
  the Start/Stop button listing `run-*.sh` files from the configured install
  path. It is editable while the server is not running and greyed out (keeping
  the last selected value) while the server is running. The selection is
  session-only and is never written back to the configuration.
- **Default run script fallback.** The config drop-down is now labeled
  "Default run script"; when the popup has no selection, Start falls back to
  it, and Start is enabled whenever a script resolves.

### Changed

- Start/hint logic now uses the effective script (popup selection, or the
  configured default) instead of the configured script alone.

### Removed

- Free-text `runScript` config entry (hard break). Existing users re-select
  the install path and default run script once in widget settings.

## v0.1.1 — 2026-12-01

- Widget icon, packaging, and docs restructure.

## v0.1.0 — 2026-12-01

- Initial release: start/stop/status, model name, live prefill/decode
  throughput.
