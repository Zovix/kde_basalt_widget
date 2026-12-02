#!/usr/bin/env bash
# Checks the panel sizing contract of package/contents/ui/CompactRepresentation.qml
# (no Plasma, no network: pure QML geometry).
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
CXXFLAGS="${CXXFLAGS:-$(pkg-config --cflags Qt6Qml Qt6Gui 2>/dev/null || echo '-I/usr/include/qt6')}"
LDFLAGS="${LDFLAGS:-$(pkg-config --libs Qt6Qml Qt6Gui 2>/dev/null || echo '-lQt6Qml -lQt6Gui -lQt6Core')}"
c++ -fPIC -O0 "$ROOT/qml_probe.cpp" -o "$OUT/qml_probe" $CXXFLAGS $LDFLAGS
OUT2="$(QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-minimal}" "$OUT/qml_probe" "$ROOT/panel_size_test.qml")"
printf '%s\n' "$OUT2"
printf '%s\n' "$OUT2" | grep -q 'ALL PASS' || { echo "TEST FAILED"; exit 1; }
