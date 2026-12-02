#!/usr/bin/env bash
# Build the C++ QML plugin, install it, install the plasmoid, and make the
# widget findable by plasmashell.
#
# THIS WILL NOT start or stop the Basalt server. It only installs files and
# writes an environment file for Plasma.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/build"
PLUGIN_ID="org.kde.basaltwidget"
PLASMOID_DIR="$HOME/.local/share/plasma/plasmoids/$PLUGIN_ID"

cmake -B "$BUILD" -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD"
cmake --install "$BUILD" --prefix "$HOME/.local"

mkdir -p "$PLASMOID_DIR"
cp -a "$ROOT/package/." "$PLASMOID_DIR/"

# Install the widget icon into the user icon theme (metadata.json references
# it by name, "org.kde.basaltwidget", resolved via the standard icon theme).
ICON_SRC="$ROOT/package/contents/images/icon.svg"
ICON_DIR="$HOME/.local/share/icons/hicolor/scalable/apps"
mkdir -p "$ICON_DIR"
cp -a "$ICON_SRC" "$ICON_DIR/$PLUGIN_ID.svg"

# Make plasmashell (re)load the plugin from the local install.
# Two places, because Plasma 6 starts plasmashell as a *systemd user service*
# and that manager does not read plasma-workspace/env:
#   1) ~/.config/environment.d  -> read by systemd --user, applies at next login
#   2) ~/.config/plasma-workspace/env -> classic startplasma session scripts
ENV_DIR="$HOME/.config/plasma-workspace/env"
mkdir -p "$ENV_DIR"
cat > "$ENV_DIR/basalt-widget.sh" <<'EOF'
export QML_IMPORT_PATH="$HOME/.local/lib64/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
EOF

ENV_D_DIR="$HOME/.config/environment.d"
mkdir -p "$ENV_D_DIR"
cat > "$ENV_D_DIR/kde-plasma-qml-import.conf" <<EOF
# Added by $ROOT/install.sh
# Makes locally-installed QML modules visible to KDE session services that are
# started by the systemd user manager (plasmashell etc.). environment.d is
# read by systemd --user, so it applies to the next login too.
QML_IMPORT_PATH=$HOME/.local/lib64/qml
EOF

# Also push it into the *running* systemd user environment, so plasmashell can
# be restarted below without logging out first.
if systemctl --user set-environment "QML_IMPORT_PATH=$HOME/.local/lib64/qml" 2>/dev/null; then
    echo "Exported QML_IMPORT_PATH into the running systemd user environment"
fi

echo
echo "Installed plasmoid -> $PLASMOID_DIR"
echo "Installed QML plugin -> $HOME/.local/lib64/qml/org/kde/basaltwidget"
echo
echo "Now restart plasmashell so it picks up QML_IMPORT_PATH and the plasmoid:"
echo
echo "    systemctl --user restart plasma-plasmashell.service"
echo
echo "DO NOT use 'kquitapp6 plasmashell' on Plasma 6: the shell is a systemd"
echo "service with Restart=on-failure, so a clean quit leaves you with no panel"
echo "and nothing brings it back (start it again with"
echo "'systemctl --user start plasma-plasmashell.service')."
