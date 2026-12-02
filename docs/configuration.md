# Configuration

Right-click the widget → *Configure*:

- **Install path** — the Basalt install directory (e.g. `~/Builds/basalt`).
  Editable text field with a *Browse…* button that opens a folder picker.
  The run script drop-down re-lists whenever this changes.
- **Default run script** — drop-down listing all `run-*.sh` files directly
  inside the install path (non-recursive). This is the fallback used when the
  widget popup does not select a script; it is `exec`'d on Start, so the
  spawned PID *is* the server PID.
- **Port** — metrics port (default `8080`).

The full launch path is `<installPath>/<selected run-*.sh file>`. The widget
stores just the directory and the filename separately; it never reads other
files from the directory.

## Popup run-script selector

The widget popup has its own drop-down above the Start/Stop button listing
`run-*.sh` files from the configured install path:

- Server not running → the drop-down is editable; choosing a script makes the
  next Start use that script.
- Server running → the drop-down is greyed out (it keeps the last selected
  value; nothing can be changed mid-run).
- The selection is session-only (never written back to the config).

If no script is selected in the popup, Start falls back to the *Default run
script* from the configuration.
