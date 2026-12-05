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
    // without changing the visual design. The outer Item adds a padded frame
    // around the single ColumnLayout (a ColumnLayout has no padding of its
    // own, and Layout.margins on the root would be ignored here).
    // The root of the full representation MUST stay a ColumnLayout (or any
    // item whose DIRECT children carry Layout.* attached properties):
    // PlasmaQuick::AppletQuickItem::connectLayoutAttached walks the direct
    // children of the representation for Layout.minimum/preferred/maximum/
    // fill* properties and propagates them to the plasmoid — that is what
    // sizes the popup. An Item wrapper whose only child is the layout itself
    // matches nothing, no size hints propagate, and the popup sticks at a
    // stale/fallback height (diagnosed 2026-12-05 with runtime logging).
    fullRepresentation: ColumnLayout {
        id: popupCol

        readonly property color dimColor: Qt.alpha(Kirigami.Theme.textColor, 0.65)

        implicitWidth: 300
        spacing: Kirigami.Units.smallSpacing / 2

        // Top breathing room (a ColumnLayout has no padding of its own).
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 6
        }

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
                // Reserve room for the web button on the right.
                width: parent.width - 11 - Kirigami.Units.smallSpacing - webButton.width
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
                width: parent.width - 11 - Kirigami.Units.smallSpacing - webButton.width
                text: metrics.serverReachable ? metrics.statusText
                    : (root.starting ? "Starting the server…" : "Stopped")
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                color: popupCol.dimColor
                elide: Text.ElideRight
            }

            // Opens Basalt's own web UI (served on the same port as
            // /metrics) in the default browser. Only shown while the
            // server is reachable — a dead button on a stopped engine
            // is just noise.
            PlasmaComponents.ToolButton {
                id: webButton
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 2
                flat: true
                visible: metrics.serverReachable
                implicitWidth: 28
                implicitHeight: 28
                // Breeze symbolic "open externally" glyph (square with an
                // arrow breaking out of the corner) — monochrome line art
                // in the same family as the document-import/export glyphs
                // in the chips. ("view-web-symbolic" does not exist in
                // Breeze; it rendered as a fallback icon.)
                icon.name: "external-link-symbolic"
                icon.color: Kirigami.Theme.textColor
                // Attached-property tooltip (PlasmaComponents3 style).
                PlasmaComponents.ToolTip.text: "Open Basalt's local web interface in your browser."
                PlasmaComponents.ToolTip.visible: webButton.hovered
                PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                onClicked: Qt.openUrlExternally("http://127.0.0.1:" + root.port + "/")
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
            color: root.emberOrange
        }

        // ---- metric chips ----
        // Visual language borrowed from the Advanced Weather Widget's
        // popup: each metric is a full-width chip (rounded rect, textColor
        // @ 6 %, 36 px tall) holding one "icon · dim label · value" line.
        //
        // Chips are anchored with a visible-aware y chain, NOT a Column /
        // ColumnLayout: a positioner whose children bind their width back
        // to the positioner (or an ancestor) collapses its implicitHeight
        // to 0 on Qt 6.12 (reproduced headlessly), and nested layouts are
        // banned here anyway (see the crash note above). chipCount below
        // must mirror the visible: conditions of the chips.
        Item {
            id: chipBlock
            Layout.fillWidth: true

            // Request chips: live stats while a request is in flight,
            // otherwise the newest completed request's. Hidden entirely
            // when neither is available (e.g. before the first request
            // ever ran).
            readonly property bool hasLast: metrics.lastTtftText.length > 0
                || metrics.lastHitRateText.length > 0
                || metrics.lastOutputText.length > 0
            readonly property bool showReq: metrics.liveGenerating || hasLast
            // Spec chips join the idle group only when the server reports
            // them (older servers / non-speculative setups have neither).
            readonly property bool showDraftAcc: hasLast && !metrics.liveGenerating
                && metrics.lastDraftAccText.length > 0
            readonly property bool showDraftLen: hasLast && !metrics.liveGenerating
                && metrics.lastDraftLenText.length > 0

            // 36 px chip + 4 px gap per row; keep in sync with the chips'
            // visible: conditions below.
            readonly property int idleReqCount: hasLast ? 3
                + (showDraftAcc ? 1 : 0) + (showDraftLen ? 1 : 0) : 0
            readonly property int chipCount: 2
                + (metrics.queuedRequests > 0 ? 1 : 0)
                + (metrics.totalSlots > 1 ? 1 : 0)
                + (metrics.liveGenerating ? 3 : idleReqCount)
            implicitHeight: chipCount > 0 ? chipCount * 40 - 4 : 0

            // Chip recipe: [10px pad] icon  label  value [10px pad].
            // Label is dimmed, value is bold and brighter — same emphasis
            // split as the weather chips, same default font size.
            component MetricChip: Rectangle {
                id: chip
                required property string caption
                required property string value
                property string iconSource: ""

                anchors.left: parent.left
                anchors.right: parent.right
                height: 36
                radius: 6
                color: Qt.alpha(Kirigami.Theme.textColor, 0.06)

                // icon + dim label on the left, value on the right.
                Kirigami.Icon {
                    id: chipIcon
                    visible: chip.iconSource.length > 0
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16
                    height: 16
                    source: chip.iconSource
                    color: popupCol.dimColor
                }
                Text {
                    id: chipCaption
                    anchors.left: chipIcon.right
                    anchors.leftMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    text: chip.caption
                    font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                    color: popupCol.dimColor
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.left: chipCaption.right
                    anchors.leftMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: chip.value
                    font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                    font.bold: true
                    color: Kirigami.Theme.textColor
                    elide: Text.ElideRight
                }
            }

            MetricChip {
                id: chipPrefill
                y: 0
                caption: "Prefill"
                value: metrics.prefillText
                iconSource: "document-import-symbolic"
            }
            MetricChip {
                id: chipDecode
                y: chipPrefill.y + (chipPrefill.visible ? 40 : 0)
                caption: "Decode"
                value: metrics.decodeText
                iconSource: "document-export-symbolic"
            }
            MetricChip {
                id: chipQueued
                visible: metrics.queuedRequests > 0
                y: chipDecode.y + (chipDecode.visible ? 40 : 0)
                caption: "Queued"
                value: String(metrics.queuedRequests)
            }
            MetricChip {
                id: chipSlots
                visible: metrics.totalSlots > 1
                y: chipQueued.y + (chipQueued.visible ? 40 : 0)
                caption: "Slots"
                value: metrics.activeSlots + "/" + metrics.totalSlots
            }
            MetricChip {
                id: chipTtft
                visible: chipBlock.hasLast && !metrics.liveGenerating
                y: chipSlots.y + (chipSlots.visible ? 40 : 0)
                caption: "TTFT"
                value: metrics.lastTtftText
            }
            MetricChip {
                id: chipCacheHit
                visible: chipBlock.hasLast && !metrics.liveGenerating
                y: chipTtft.y + (chipTtft.visible ? 40 : 0)
                caption: "Cache hit"
                value: metrics.lastHitRateText
            }
            MetricChip {
                id: chipOutput
                visible: chipBlock.hasLast && !metrics.liveGenerating
                y: chipCacheHit.y + (chipCacheHit.visible ? 40 : 0)
                caption: "Output"
                value: metrics.lastOutputText
            }
            // Speculative-decode quality of the newest request.
            MetricChip {
                id: chipDraftAcc
                visible: chipBlock.showDraftAcc
                y: chipOutput.y + (chipOutput.visible ? 40 : 0)
                caption: "Draft acc"
                value: metrics.lastDraftAccText
            }
            MetricChip {
                id: chipDraftLen
                visible: chipBlock.showDraftLen
                y: chipDraftAcc.y + (chipDraftAcc.visible ? 40 : 0)
                caption: "Draft len"
                value: metrics.lastDraftLenText
            }
            MetricChip {
                id: chipPrompt
                visible: metrics.liveGenerating
                y: chipDraftLen.y + (chipDraftLen.visible ? 40 : 0)
                caption: "Prompt"
                value: metrics.livePromptText
            }
            MetricChip {
                id: chipGen
                visible: metrics.liveGenerating
                y: chipPrompt.y + (chipPrompt.visible ? 40 : 0)
                caption: "Gen"
                value: metrics.liveGeneratedText
            }
            MetricChip {
                id: chipElapsed
                visible: metrics.liveGenerating
                y: chipGen.y + (chipGen.visible ? 40 : 0)
                caption: "Elapsed"
                value: metrics.liveElapsedText
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
            color: root.emberOrange
        }

        // ---- all-time bests + history size, quiet ----
        Text {
            id: statsRow
            Layout.fillWidth: true
            readonly property string bestText: {
                var parts = []
                if (metrics.bestPrefillText.length > 0) {
                    parts.push(metrics.bestPrefillText)
                }
                if (metrics.bestDecodeText.length > 0) {
                    parts.push(metrics.bestDecodeText)
                }
                return parts.length > 0 ? ("Best " + parts.join(" / ")) : ""
            }
            readonly property string statsText: {
                var parts = []
                if (bestText.length > 0) {
                    parts.push(bestText)
                }
                if (metrics.requestCount > 0) {
                    parts.push(metrics.requestCount + " requests")
                }
                return parts.join(" · ")
            }
            visible: statsText.length > 0
            text: statsText
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            color: Qt.alpha(Kirigami.Theme.textColor, 0.4)
            elide: Text.ElideRight
        }

        // Second divider, only when the stats line above is shown — the
        // popup then reads: divider, stats, divider, run-script section.
        Kirigami.Separator {
            Layout.fillWidth: true
            color: root.emberOrange
            visible: statsRow.statsText.length > 0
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
            color: popupCol.dimColor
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

        // ---- footer: engine info + quantisation + context, quiet ----
        Text {
            Layout.fillWidth: true
            readonly property string footerText: {
                var parts = []
                if (metrics.engineInfo.length > 0) {
                    parts.push(metrics.engineInfo)
                }
                if (metrics.quantText.length > 0) {
                    parts.push(metrics.quantText)
                }
                if (metrics.contextText.length > 0) {
                    parts.push("ctx " + metrics.contextText)
                }
                return parts.join(" · ")
            }
            visible: footerText.length > 0
            text: footerText
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            color: Qt.alpha(Kirigami.Theme.textColor, 0.5)
            elide: Text.ElideRight
        }

        // Bottom breathing room.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 6
        }
    }
}
