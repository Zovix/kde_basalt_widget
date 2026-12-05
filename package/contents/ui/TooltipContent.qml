import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Hover-tooltip content for the panel representation. Instantiated as
// Plasmoid.toolTipItem in main.qml — the Plasma 6 hook that replaces the
// built-in metadata tooltip with a custom item on panel hover.
//
// Like the popup in main.qml this is deliberately a flat, single-level
// layout with anchor-positioned rows: nested layouts and Repeater
// delegates in plasmoid QML crashed plasmashell once (2026-12-01), so
// nothing here uses them.
//
// Two variants:
//   serverReachable  → status card: dot + model header, status line,
//                      Prefill / Decode rows, Queued row (only when > 0),
//                      and a quiet "Basalt <version> · ctx <n>" footer.
//   !serverReachable → compact down card: dot + "Basalt — <state>" and,
//                      when there is one, the error text. No empty rows.
//
// All inputs are plain properties bound from main.qml, so this file is
// exercisable in a bare QQmlEngine (see tests/).
Item {
    id: tt

    // ---- inputs (bound from main.qml) ----
    property bool serverReachable: false
    property bool starting: false
    property color dotColor: "#7f8388"
    property string modelName: ""
    property string statusText: ""
    property string prefillText: "—"
    property string decodeText: "—"
    property int queuedRequests: 0
    property string engineInfo: ""     // e.g. "Basalt 0.6.2"
    property string contextText: ""    // e.g. "262144"
    property string downText: "Basalt — stopped" // header for the down card
    property string downError: ""      // optional second line

    readonly property int rowHeight: 26
    readonly property int dotSize: 11
    // Basalt's "ember" accent (serve/web/app.css --ember), used for the
    // divider lines to tie the card to the engine's own styling.
    readonly property color emberOrange: "#F2662B"

    implicitWidth: 260
    implicitHeight: contentCol.implicitHeight

    // Fixed 8 px insets, matching the popup's visual weight.
    ColumnLayout {
        id: contentCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Kirigami.Units.smallSpacing / 2

        // ---- header: dot + title ----
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: tt.serverReachable ? 42 : 24

            Rectangle {
                id: ttDot
                width: tt.dotSize
                height: tt.dotSize
                radius: tt.dotSize / 2
                color: tt.dotColor
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
            }

            // Reachable: model name over status line (same block as popup).
            Text {
                id: ttHeaderModel
                anchors.left: ttDot.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.top: parent.top
                visible: tt.serverReachable
                width: parent.width - tt.dotSize - Kirigami.Units.smallSpacing
                text: tt.modelName || "Basalt"
                font.bold: true
                color: Kirigami.Theme.textColor
                elide: Text.ElideRight
            }

            Text {
                id: ttHeaderStatus
                anchors.left: ttDot.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.top: ttHeaderModel.bottom
                visible: tt.serverReachable
                width: parent.width - tt.dotSize - Kirigami.Units.smallSpacing
                text: tt.statusText
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
                elide: Text.ElideRight
            }

            // Down card: single line, dimmed like the panel label.
            Text {
                anchors.left: ttDot.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.verticalCenter: parent.verticalCenter
                visible: !tt.serverReachable
                width: parent.width - tt.dotSize - Kirigami.Units.smallSpacing
                text: tt.downText
                font.bold: true
                color: Qt.alpha(Kirigami.Theme.textColor, 0.75)
                elide: Text.ElideRight
            }
        }

        // Down card: error line under the header, nothing else.
        Text {
            Layout.fillWidth: true
            visible: !tt.serverReachable && tt.downError.length > 0
            text: tt.downError
            wrapMode: Text.WordWrap
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            color: Qt.alpha(Kirigami.Theme.textColor, 0.6)
        }

        Kirigami.Separator {
            Layout.fillWidth: true
            visible: tt.serverReachable
            color: tt.emberOrange
        }

        // ---- metric rows (reachable only) ----
        Item {
            Layout.fillWidth: true
            visible: tt.serverReachable
            Layout.preferredHeight: tt.rowHeight * 2 + (tt.queuedRequests > 0 ? tt.rowHeight : 0)

            // Row glyphs: Breeze symbolic icons tinted like the label text.
            // import = Prefill (prompt side), export = Decode (generation
            // side); both rotated 180° so the arrow points right, matching
            // the reading direction of the rows. System icon names, not
            // bundled: char-white-style sets are not license-clean to ship,
            // and Breeze is the Plasma default everywhere.
            readonly property color rowIconColor: Qt.alpha(Kirigami.Theme.textColor, 0.65)

            Kirigami.Icon {
                id: ttPrefillIcon
                anchors.left: parent.left
                anchors.verticalCenter: ttPrefillLabel.verticalCenter
                width: 14
                height: 14
                source: "document-import-symbolic"
                rotation: 180
                color: parent.rowIconColor
            }
            Text {
                id: ttPrefillLabel
                anchors.left: ttPrefillIcon.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                width: 64
                anchors.top: parent.top
                text: "Prefill"
                // Same size as the metric value (which inherits the default
                // font size), just dimmed — no size hierarchy within a row.
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                color: parent.rowIconColor
                elide: Text.ElideRight
            }
            Text {
                anchors.left: ttPrefillLabel.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.right: parent.right
                anchors.verticalCenter: ttPrefillLabel.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: tt.prefillText
                font.family: "monospace"
                color: Kirigami.Theme.textColor
                elide: Text.ElideRight
            }

            Kirigami.Icon {
                id: ttDecodeIcon
                anchors.left: parent.left
                anchors.verticalCenter: ttDecodeLabel.verticalCenter
                width: 14
                height: 14
                source: "document-export-symbolic"
                rotation: 180
                color: parent.rowIconColor
            }
            Text {
                id: ttDecodeLabel
                anchors.left: ttDecodeIcon.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                width: 64
                anchors.top: ttPrefillLabel.bottom
                text: "Decode"
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                color: parent.rowIconColor
                elide: Text.ElideRight
            }
            Text {
                anchors.left: ttDecodeLabel.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.right: parent.right
                anchors.verticalCenter: ttDecodeLabel.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: tt.decodeText
                font.family: "monospace"
                color: Kirigami.Theme.textColor
                elide: Text.ElideRight
            }

            Text {
                id: ttQueuedLabel
                anchors.left: parent.left
                width: 64
                anchors.top: ttDecodeLabel.bottom
                visible: tt.queuedRequests > 0
                text: "Queued"
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                color: parent.rowIconColor
                elide: Text.ElideRight
            }
            Text {
                anchors.left: ttQueuedLabel.right
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.right: parent.right
                anchors.verticalCenter: ttQueuedLabel.verticalCenter
                horizontalAlignment: Text.AlignRight
                visible: tt.queuedRequests > 0
                text: String(tt.queuedRequests)
                font.family: "monospace"
                color: Kirigami.Theme.textColor
                elide: Text.ElideRight
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
            visible: tt.serverReachable
            color: tt.emberOrange
        }

        // ---- footer: "Basalt <version> · ctx <n>", hidden when unknown ----
        Text {
            Layout.fillWidth: true
            visible: tt.serverReachable
                && (tt.engineInfo.length > 0 || tt.contextText.length > 0)
            text: {
                if (tt.engineInfo.length > 0 && tt.contextText.length > 0) {
                    return tt.engineInfo + " · ctx " + tt.contextText
                }
                if (tt.engineInfo.length > 0) {
                    return tt.engineInfo
                }
                return "ctx " + tt.contextText
            }
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            color: Qt.alpha(Kirigami.Theme.textColor, 0.5)
            elide: Text.ElideRight
        }
    }
}