# Configuration

Right-click the widget → *Configure*:

- **Install path** — the Basalt install directory (e.g. `~/Builds/basalt`).
  Editable text field with a *Browse…* button that opens a folder picker.
  The run script drop-down re-lists whenever this changes.
- **Run script** — drop-down listing all `run-*.sh` files directly inside the
  install path (non-recursive). The selected script is launched when you press
  Start; it is `exec`'d, so the spawned PID *is* the server PID.
- **Port** — metrics port (default `8080`).

The full launch path is `<installPath>/<selected run-*.sh file>`. The widget
stores just the directory and the filename separately; it never reads other
files from the directory.
