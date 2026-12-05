import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import org.kde.basaltwidget

PlasmoidItem {
    id: root

    // ---- config ----
    readonly property string installPath: (plasmoid.configuration.installPath || "").replace(/\/+$/, "")
    readonly property string runScriptName: plasmoid.configuration.runScriptName || ""
    readonly property string runScript: (installPath && runScriptName) ? installPath + "/" + runScriptName : ""
    // FolderListModel falls back to the process' current directory when its
    // folder is empty or unresolvable, and neither ~ nor relative paths are
    // expanded, so a script listing only means anything for an absolute path.
    readonly property bool installPathUsable: installPath.startsWith("/")

    // ---- popup run-script selector (session-only, not persisted) ----
    property string popupScriptName: ""
    readonly property string effectiveScriptName: popupScriptName.length > 0 ? popupScriptName : runScriptName
    readonly property string effectiveRunScript: (installPath && effectiveScriptName) ? installPath + "/" + effectiveScriptName : ""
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
    readonly property bool canStart: !metrics.serverReachable && !basaltToggle.running && effectiveRunScript.length > 0
    readonly property color dotColor: metrics.serverReachable ? "#3ddc84"
        : (starting ? "#f5c518" : "#7f8388")
    // Basalt's "ember" accent (serve/web/app.css --ember); divider lines in
    // the popup and the hover tooltip match the engine's own styling.
    readonly property color emberOrange: "#F2662B"

    // Hover shows the rich TooltipContent card via Plasmoid.toolTipItem —
    // the official Plasma 6 hook for custom panel tooltips; setting it also
    // replaces Plasma's built-in metadata (Description) tooltip. (A
    // PlasmaCore.ToolTipArea inside the compact representation did not fire:
    // the C++ area never opened its popup, and `toolTipMainText: ""` did not
    // suppress the metadata tooltip either.)
    toolTipItem: TooltipContent {
        serverReachable: metrics.serverReachable
        starting: root.starting
        dotColor: root.dotColor
        modelName: metrics.serverReachable ? (metrics.modelName || "Basalt") : "Basalt"
        statusText: metrics.statusText
        prefillText: metrics.prefillText
        decodeText: metrics.decodeText
        queuedRequests: metrics.queuedRequests
        engineInfo: metrics.engineInfo
        contextText: metrics.contextText
        downText: "Basalt — " + (root.starting ? "starting" : "stopped")
        downError: basaltToggle.action === "idle" ? "" : basaltToggle.action
    }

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
    // No nested layouts and no Repeater here on purpose: the nested
    // ColumnLayout/RowLayout + Repeater delegate pattern (and the layout-engine
    // attached-property reads during setExpanded) has crashed plasmashell
    // before (QGridLayoutEngine -> qmlAttachedPropertiesObject). Flat
    // single-level layout + anchor-positioned rows avoids that class of bug
    // without changing the visual design.
    fullRepresentation: ColumnLayout {
        id: fullView

        implicitWidth: 260
        spacing: Kirigami.Units.smallSpacing / 2

        // ---- header: dot + model + status (one flat row, anchored) ----
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 42

            Rectangle {
                id: dot
                width: 11
                height: 11
                radius: 5.5
                color: root.dotColor
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                id: headerModel
                anchors.left: dot.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.top: parent.top
                width: parent.width - 11 - Kirigami.Units.smallSpacing
                text: metrics.serverReachable ? (metrics.modelName || "Basalt") : "Basalt"
                font.bold: true
                elide: Text.ElideRight
                color: Kirigami.Theme.textColor
            }

            Text {
                id: headerStatus
                anchors.left: dot.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.top: headerModel.bottom
                width: parent.width - 11 - Kirigami.Units.smallSpacing
                text: metrics.serverReachable ? metrics.statusText
                    : (root.starting ? "Starting the server…" : "Stopped")
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
                elide: Text.ElideRight
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
            color: root.emberOrange
        }

        // ---- metrics: label on the left, value on the right (no Repeater) ----
        // Same treatment as the hover tooltip (TooltipContent.qml): Breeze
        // symbolic glyphs before Prefill/Decode, labels at the metric's font
        // size but dimmed — no size hierarchy within a row.
        Item {
            Layout.fillWidth: true

            readonly property int metricsHeight: 26 * 2 + (metrics.queuedRequests > 0 ? 26 : 0)
            readonly property color rowDimColor: Qt.alpha(Kirigami.Theme.textColor, 0.65)

            Layout.preferredHeight: metricsHeight

            Kirigami.Icon {
                id: rowPrefillIcon
                anchors.left: parent.left
                anchors.verticalCenter: rowPrefillLabel.verticalCenter
                width: 14
                height: 14
                source: "document-import-symbolic"
                rotation: 180
                color: parent.rowDimColor
            }
            Text {
                id: rowPrefillLabel
                anchors.left: rowPrefillIcon.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                width: 64
                anchors.top: parent.top
                text: "Prefill"
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                color: parent.rowDimColor
                elide: Text.ElideRight
            }
            Text {
                id: rowPrefillValue
                anchors.left: rowPrefillLabel.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.right: parent.right
                anchors.verticalCenter: rowPrefillLabel.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: metrics.prefillText
                font.family: "monospace"
                color: Kirigami.Theme.textColor
                elide: Text.ElideRight
            }

            Kirigami.Icon {
                id: rowDecodeIcon
                anchors.left: parent.left
                anchors.verticalCenter: rowDecodeLabel.verticalCenter
                width: 14
                height: 14
                source: "document-export-symbolic"
                rotation: 180
                color: parent.rowDimColor
            }
            Text {
                id: rowDecodeLabel
                anchors.left: rowDecodeIcon.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                width: 64
                anchors.top: rowPrefillLabel.bottom
                anchors.topMargin: 0
                text: "Decode"
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                color: parent.rowDimColor
                elide: Text.ElideRight
            }
            Text {
                id: rowDecodeValue
                anchors.left: rowDecodeLabel.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.right: parent.right
                anchors.verticalCenter: rowDecodeLabel.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: metrics.decodeText
                font.family: "monospace"
                color: Kirigami.Theme.textColor
                elide: Text.ElideRight
            }

            Text {
                id: rowQueuedLabel
                anchors.left: parent.left
                width: 64
                anchors.top: rowDecodeLabel.bottom
                visible: metrics.queuedRequests > 0
                text: "Queued"
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                color: parent.rowDimColor
                elide: Text.ElideRight
            }
            Text {
                id: rowQueuedValue
                anchors.left: rowQueuedLabel.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.right: parent.right
                anchors.verticalCenter: rowQueuedLabel.verticalCenter
                horizontalAlignment: Text.AlignRight
                visible: metrics.queuedRequests > 0
                text: String(metrics.queuedRequests)
                font.family: "monospace"
                color: Kirigami.Theme.textColor
                elide: Text.ElideRight
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
            color: root.emberOrange
        }

        // ---- run script selector (session-only, disabled while running) ----
        // Lists run-*.sh files directly inside the install path.
        FolderListModel {
            id: popupScriptsModel
            folder: root.installPathUsable ? "file://" + root.installPath : ""
            nameFilters: ["run-*.sh"]
            showDirs: false
            showDotAndDotDot: false
            showHidden: false
            sortField: FolderListModel.Name

            onStatusChanged: {
                // The model loads asynchronously; only act on a finished
                // load, otherwise the selection would be lost before the
                // scripts are listed.
                if (popupScriptsModel.status !== FolderListModel.Ready
                        || !root.installPathUsable) {
                    return
                }
                if (root.popupScriptName === "") {
                    return
                }
                for (let i = 0; i < popupScriptsModel.count; ++i) {
                    if (popupScriptsModel.get(i, "fileName") === root.popupScriptName) {
                        scriptCombo.currentIndex = i
                        return
                    }
                }
                // Selection is no longer present in this directory.
                scriptCombo.currentIndex = -1
                root.popupScriptName = ""
            }
        }

        Text {
            Layout.fillWidth: true
            text: "Run script"
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
            visible: root.installPathUsable
                && (popupScriptsModel.count > 0 || root.popupScriptName.length > 0)
        }

        PlasmaComponents.ComboBox {
            id: scriptCombo
            Layout.fillWidth: true
            // Same condition as the label above: with no install path (or no
            // run-*.sh in it) there is nothing to pick, and a lone empty
            // drop-down is just noise. The model stays unbound while the path is
            // unusable so the folder model can not list the CWD instead.
            visible: root.installPathUsable
                && (popupScriptsModel.count > 0 || root.popupScriptName.length > 0)
            model: root.installPathUsable ? popupScriptsModel : null
            textRole: "fileName"
            currentIndex: -1
            enabled: !metrics.serverReachable && !basaltToggle.running
            onCurrentTextChanged: {
                if (currentText !== root.popupScriptName) {
                    root.popupScriptName = currentText
                }
            }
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
                    basaltToggle.start(root.effectiveRunScript)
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
                if (!metrics.serverReachable && root.installPath.length > 0
                        && !root.installPathUsable) {
                    return "Install path must be an absolute path (no ~ or relative paths)."
                }
                if (!metrics.serverReachable && root.effectiveRunScript.length === 0) {
                    return "Set the install path and run script in the widget settings to enable Start."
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
