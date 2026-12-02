# Changelog

All notable changes to this project are documented in this file.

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
