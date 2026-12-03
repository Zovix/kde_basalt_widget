#!/usr/bin/env bash
# Exercises the real src/basalttoggle.cpp lifecycle (start / crash recovery /
# stop / validation messages) against FAKE systemctl + systemd-run binaries and
# a throwaway unit name, so nothing in the real systemd user manager is touched.
#
# Isolation contract — all three are required:
#   BASALT_WIDGET_UNIT   the real basalt-server.service is never named
#   PATH=$SB/fakebin:... only the fakes are executed (never real systemctl)
#   HOME                 the legacy pidfile path is sandboxed
# The test itself fails loudly if the real unit name ever shows up in the log.
#
#   ./tests/toggle_test.sh
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC="$ROOT/../src"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

# moc is not on PATH here (and not in /usr/lib/qt6/bin or libexec either).
MOC="${MOC:-/usr/lib/qt6/moc}"
if [ ! -x "$MOC" ]; then
    echo "moc not found at $MOC — set MOC=/path/to/moc" >&2
    exit 1
fi

CXXFLAGS="${CXXFLAGS:-$(pkg-config --cflags Qt6Qml Qt6Core 2>/dev/null || echo '-I/usr/include/qt6')}"
LDFLAGS="${LDFLAGS:-$(pkg-config --libs Qt6Qml Qt6Core 2>/dev/null || echo '-lQt6Qml -lQt6Core')}"

"$MOC" "$SRC/basalttoggle.h" -o "$OUT/moc_basalttoggle.cpp" 2>/dev/null
c++ -fPIC -O0 -std=c++17 -I"$SRC" $CXXFLAGS \
    "$ROOT/toggle_test.cpp" "$OUT/moc_basalttoggle.cpp" "$SRC/basalttoggle.cpp" \
    -o "$OUT/toggle_test" $LDFLAGS

# ---------------------------------------------------------------- sandbox ----
SB="$OUT/sandbox"
mkdir -p "$SB/home" "$SB/fakebin" "$SB/install"

export BASALT_WIDGET_UNIT="basalt-widget-test.service"
export BASALT_TEST_STATE="$SB/state"
export BASALT_TEST_LOG="$SB/log"
export HOME="$SB/home"
export BASALT_TEST_SCRIPT="$SB/install/run-test.sh"
export BASALT_TEST_NONEXEC="$SB/install/run-notexec.sh"
export BASALT_TEST_MISSING="$SB/install/run-missing.sh"

echo inactive > "$BASALT_TEST_STATE"
: > "$BASALT_TEST_LOG"
printf '#!/bin/sh\nexec /bin/true\n' > "$BASALT_TEST_SCRIPT"
chmod +x "$BASALT_TEST_SCRIPT"
printf 'not executable at all\n' > "$BASALT_TEST_NONEXEC"

# Fake `systemctl --user is-active|reset-failed|stop <unit>` backed by $STATE.
# is-active prints the state and exits non-zero unless active, like systemd.
cat > "$SB/fakebin/systemctl" <<'FAKE'
#!/usr/bin/env bash
echo "systemctl $*" >> "$BASALT_TEST_LOG"
if [ "${1:-}" != "--user" ]; then
    echo "fake systemctl: expected --user, got: $*" >&2
    exit 2
fi
verb="${2:-}"
state="$(cat "$BASALT_TEST_STATE" 2>/dev/null || echo inactive)"
case "$verb" in
    is-active)
        echo "$state"
        [ "$state" = "active" ] && exit 0
        exit 3
        ;;
    reset-failed)
        # systemd unloads a failed transient unit; it can then be re-created.
        echo inactive > "$BASALT_TEST_STATE"
        exit 0
        ;;
    stop)
        echo inactive > "$BASALT_TEST_STATE"
        exit 0
        ;;
    *)
        exit 0
        ;;
esac
FAKE

# Fake `systemd-run --user --unit=… <script>`: refuses to reuse a unit that is
# still loaded in `failed` state, with systemd's exact wording — this is what
# makes the F1 regression test meaningful.
cat > "$SB/fakebin/systemd-run" <<'FAKE'
#!/usr/bin/env bash
echo "systemd-run $*" >> "$BASALT_TEST_LOG"
unit=""
for a in "$@"; do
    case "$a" in --unit=*) unit="${a#--unit=}" ;; esac
done
state="$(cat "$BASALT_TEST_STATE" 2>/dev/null || echo inactive)"
if [ "$state" = "failed" ]; then
    echo "Failed to start transient service unit: Unit ${unit:-<unknown>} was already loaded or has a fragment file." >&2
    exit 1
fi
echo active > "$BASALT_TEST_STATE"
echo "Running as unit: ${unit:-<unknown>}"
exit 0
FAKE

chmod +x "$SB/fakebin/systemctl" "$SB/fakebin/systemd-run"

# ------------------------------------------------------------------- run -----
# Sanity: the fakes must win over the real binaries.
if [ "$(PATH="$SB/fakebin:$PATH" command -v systemctl)" != "$SB/fakebin/systemctl" ]; then
    echo "sandbox PATH did not pick up the fake systemctl" >&2
    exit 1
fi
export PATH="$SB/fakebin:$PATH"

OUT2="$("$OUT/toggle_test")"
printf '%s\n' "$OUT2"
printf '%s\n' "$OUT2" | grep -q 'ALL PASS' || { echo "TEST FAILED"; exit 1; }
