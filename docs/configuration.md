# Configuration

Right-click the widget → *Configure*:

- **Install path** — the Basalt install directory, **absolute** (e.g.
  `/home/you/Builds/basalt`). Editable text field with a *Browse…* button that
  opens a folder picker. The run script drop-down re-lists whenever this changes.
- **Default run script** — drop-down listing all `run-*.sh` files directly
  inside the install path (non-recursive). This is the fallback used when the
  widget popup does not select a script. On Start it is launched as the transient
  systemd user unit `basalt-server.service` (`systemd-run --user
  --working-directory=<install path>`) rather than as a child of plasmashell.
- **Port** — metrics port (default `8080`).

The full launch path is `<installPath>/<selected run-*.sh file>`. The widget
stores just the directory and the filename separately; it never reads other
files from the directory.

> **The install path must be absolute.** Nothing expands `~`, and a relative
> path would be resolved against plasmashell's own working directory, so the
> config dialog flags `~/Builds/basalt` or `Builds/basalt` with an inline
> warning and Start refuses a non-absolute script path with
> `error: run script path must be absolute: …`. A *Browse…* pick is always
> absolute, and folder names containing `#` or `%` round-trip correctly.

## Popup run-script selector

The widget popup has its own drop-down above the Start/Stop button listing
`run-*.sh` files from the configured install path:

- Server not running → the drop-down is editable; choosing a script makes the
  next Start use that script.
- Server running → the drop-down is greyed out (it keeps the last selected
  value; nothing can be changed mid-run).
- The selection is session-only (never written back to the config).
- No install path, or no `run-*.sh` in it → the drop-down is hidden entirely
  (a lone empty combo box would just be noise, and an unusable path would make
  the folder model list plasmashell's working directory instead).

If no script is selected in the popup, Start falls back to the *Default run
script* from the configuration.
