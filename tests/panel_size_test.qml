// Guards the panel representation's sizing contract (tests/panel_size_test.sh):
// the content footprint must fit inside the width the item requests from
// Plasma's panel layout, for a short *and* a pathologically long model name.
import QtQuick
import QtQuick.Layouts
import "../package/contents/ui"

QtObject {
    id: t
    property int checks: 0
    property int failures: 0

    function check(label, cond, actual) {
        t.checks++
        if (cond) {
            console.log("PASS  " + label)
        } else {
            t.failures++
            console.log("FAIL  " + label + "   got: " + actual)
        }
    }

    property CompactRepresentation shortName: CompactRepresentation {
        serverReachable: true
        label: "Basalt"
        secondary: "64 t/s"
    }

    property CompactRepresentation longName: CompactRepresentation {
        serverReachable: true
        label: "Qwen3.8-Flash-Next-NVIDIA-NVFP4-with-an-absurdly-long-suffix-1234"
        secondary: "1.2k t/s"
    }

    property Timer finale: Timer {
        interval: 800 // let Text implicit sizes settle
        running: true
        onTriggered: {
            for (var i = 0; i < 2; ++i) {
                var rep = i === 0 ? t.shortName : t.longName
                var tag = i === 0 ? "short label" : "long label"

                check(tag + ": content fits horizontally",
                      rep.contentX + rep.contentWidth <= rep.implicitWidth + 1,
                      rep.contentX + rep.contentWidth + " > " + rep.implicitWidth)
                check(tag + ": content fits vertically",
                      rep.implicitHeight >= rep.labelColHeight,
                      rep.implicitHeight + " < " + rep.labelColHeight)
                check(tag + ": Layout.preferredWidth matches implicitWidth",
                      rep.Layout.preferredWidth === rep.implicitWidth,
                      rep.Layout.preferredWidth + " != " + rep.implicitWidth)
                check(tag + ": asks for a sane panel height (<=64px)",
                      rep.implicitHeight <= 64, rep.implicitHeight)
                console.log("      " + tag + " -> implicitWidth=" + rep.implicitWidth
                            + " contentRight=" + (rep.contentX + rep.contentWidth)
                            + " implicitHeight=" + rep.implicitHeight)
            }

            check("width stays bounded regardless of model name length",
                  t.longName.implicitWidth <= t.longName.labelMaxWidth + t.longName.dotSize
                        + 2 * t.longName.hMargin + 2 * 4 + 1,
                  t.longName.implicitWidth)
            check("long label is wider than short label (it does use its space)",
                  t.longName.implicitWidth > t.shortName.implicitWidth,
                  t.longName.implicitWidth + " vs " + t.shortName.implicitWidth)

            console.log(t.failures === 0 ? ("ALL PASS (" + t.checks + " checks)")
                                          : (t.failures + " FAILURES of " + t.checks))
            Qt.exit(t.failures === 0 ? 0 : 1)
        }
    }
}
