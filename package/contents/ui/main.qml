import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import org.kde.basaltwidget

PlasmoidItem {
    id: root

    // ---- config ----
    readonly property string runScript: plasmoid.configuration.runScript || ""
    readonly property int port: {
        var p = plasmoid.configuration.port
        return (typeof p === "number" && p > 0) ? p : 8080
    }

    // ---- C++ backend: owns the server process that *this* widget started ----
    BasaltToggle {
        id: basaltToggle
    }

    // ---- metrics (GET /metrics every 2 s, see MetricsPoller.qml) ----
    MetricsPoller {
        id: metrics
        port: root.port
    }

    // ---- size hints for Plasma's panel/desktop layout ----
    // `compactRepresentation` is a QQmlComponent, not the item — reading
    // `.implicitWidth` off it yields undefined. `compactRepresentationItem`
    // is the actual (readonly) item, null until the representation is created.
    readonly property int panelWidth: compactRepresentationItem ? compactRepresentationItem.implicitWidth : 200
    readonly property int panelHeight: compactRepresentationItem ? compactRepresentationItem.implicitHeight : 40
    implicitWidth: panelWidth
    implicitHeight: panelHeight
    switchWidth: panelWidth
    switchHeight: panelHeight

    // ---- derived state ----
    readonly property bool starting: !metrics.serverReachable && basaltToggle.running
    readonly property bool canStop: metrics.serverReachable && basaltToggle.managed
    readonly property bool canStart: !metrics.serverReachable && !basaltToggle.running && runScript.length > 0
    readonly property color dotColor: metrics.serverReachable ? "#3ddc84"
        : (starting ? "#f5c518" : "#7f8388")

    toolTipMainText: metrics.serverReachable ? (metrics.modelName || "Basalt")
        : (starting ? "Basalt — starting" : "Basalt — stopped")
    toolTipSubText: metrics.serverReachable
        ? (metrics.statusText + "\nPrefill " + metrics.prefillText + "   Decode " + metrics.decodeText)
        : basaltToggle.action

    // ------------------------------------------------------------------
    // Panel (compact) representation  (see CompactRepresentation.qml for the
    // sizing rules — the panel is a Layout and needs Layout.preferredWidth)
    // ------------------------------------------------------------------
    compactRepresentation: CompactRepresentation {
        serverReachable: metrics.serverReachable
        label: metrics.serverReachable ? (metrics.modelName || "Basalt") : "Basalt"
        secondary: metrics.decodeText
        dotColor: root.dotColor
        onClicked: root.expanded = !root.expanded
    }

    // ------------------------------------------------------------------
    // Popup / desktop (full) representation
    // ------------------------------------------------------------------
    fullRepresentation: ColumnLayout {
        id: fullView

        implicitWidth: 260
        spacing: Kirigami.Units.smallSpacing

        // ---- header: dot + model ----
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: 11
                Layout.preferredHeight: 11
                radius: 5.5
                color: root.dotColor
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    text: metrics.serverReachable ? (metrics.modelName || "Basalt") : "Basalt"
                    font.bold: true
                    elide: Text.ElideRight
                    color: Kirigami.Theme.textColor
                }

                Text {
                    Layout.fillWidth: true
                    text: metrics.serverReachable ? metrics.statusText
                        : (root.starting ? "Starting the server…" : "Stopped")
                    font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
                    elide: Text.ElideRight
                }
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        // ---- metrics: label on the left, value on the right ----
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing / 2

            Repeater {
                model: [
                    { label: "Prefill", value: metrics.prefillText, show: true },
                    { label: "Decode",  value: metrics.decodeText,  show: true },
                    { label: "Queued",  value: String(metrics.queuedRequests), show: metrics.queuedRequests > 0 }
                ]
                delegate: RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    visible: modelData.show

                    Text {
                        Layout.preferredWidth: 64
                        text: modelData.label
                        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        text: modelData.value
                        font.family: "monospace"
                        color: Kirigami.Theme.textColor
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        // ---- start / stop ----
        PlasmaComponents.Button {
            id: actionButton
            Layout.fillWidth: true
            Layout.minimumHeight: Kirigami.Units.iconSizes.small
            text: metrics.serverReachable ? "Stop server" : "Start server"
            enabled: metrics.serverReachable ? root.canStop : root.canStart
            onClicked: {
                if (metrics.serverReachable) {
                    basaltToggle.stop()
                } else {
                    basaltToggle.start(root.runScript)
                }
            }
        }

        Text {
            Layout.fillWidth: true
            visible: text.length > 0
            text: {
                if (metrics.serverReachable && !basaltToggle.managed) {
                    return "Started outside the widget — the widget will not stop it."
                }
                if (!metrics.serverReachable && root.runScript.length === 0) {
                    return "Set the run script in the widget settings to enable Start."
                }
                if (!metrics.serverReachable && basaltToggle.action !== "idle") {
                    return basaltToggle.action
                }
                return ""
            }
            wrapMode: Text.WordWrap
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            color: Qt.alpha(Kirigami.Theme.textColor, 0.6)
        }
    }
}
