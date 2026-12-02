import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Panel (compact) representation: status dot + model name + decode rate.
//
// Sizing notes (this bit bit us once): Plasma 6 lays out panel items inside a
// Layout, and the layout only honours Layout.preferredWidth/Height as the
// baseline. Setting implicitWidth alone lets Plasma hand the item a slot that
// is much narrower than what it paints, and the surplus text then overlaps the
// neighbouring plasmoid. So: implicit sizes AND Layout.preferred* are set from
// the same numbers, and the label is hard-capped so the requested width is
// predictable no matter how long the served model name is.
Item {
    id: rep

    // ---- inputs (bound from main.qml) ----
    property bool serverReachable: false
    property string label: "Basalt"
    property string secondary: "—"
    property color dotColor: "#7f8388"

    signal clicked()

    // ---- sizing constants ----
    readonly property int labelMaxWidth: Kirigami.Units.gridUnit * 8 // 144 px @ gridUnit 18
    readonly property int dotSize: Math.max(8, Kirigami.Units.iconSizes.small / 2)
    readonly property real hMargin: Kirigami.Units.smallSpacing

    implicitWidth: Math.ceil(dotSize + Kirigami.Units.smallSpacing + labelCol.implicitWidth + 2 * hMargin)
    implicitHeight: Math.ceil(Math.max(dotSize, labelCol.implicitHeight) + Kirigami.Units.smallSpacing)

    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: implicitHeight
    Layout.minimumWidth: Kirigami.Units.gridUnit * 2
    Layout.minimumHeight: Kirigami.Units.gridUnit
    Layout.fillWidth: false

    Accessible.name: rep.label + " — " + rep.secondary
    Accessible.role: Accessible.Button

    readonly property alias labelColHeight: labelCol.height

    // Exposed for tests/panel_size_test.qml: the painted footprint of the
    // content must never exceed what the item asks the panel for.
    readonly property alias contentWidth: contentRow.width
    readonly property alias contentX: contentRow.x

    Row {
        id: contentRow
        // Left-anchored on purpose: if Plasma ever hands us less width than
        // requested, surplus content must run to the right instead of painting
        // over the plasmoid to our left.
        x: rep.hMargin
        anchors.verticalCenter: parent.verticalCenter
        spacing: Kirigami.Units.smallSpacing

        Rectangle {
            id: dot
            anchors.verticalCenter: parent.verticalCenter
            width: rep.dotSize
            height: width
            radius: width / 2
            color: rep.dotColor
        }

        Column {
            id: labelCol
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            Text {
                id: labelText
                // Capped, so implicitWidth (and therefore the panel slot) does
                // not depend on how long the model name is.
                width: Math.min(implicitWidth, rep.labelMaxWidth)
                text: rep.label
                font.bold: true
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                color: rep.serverReachable ? Kirigami.Theme.textColor
                    : Qt.alpha(Kirigami.Theme.textColor, 0.6)
                elide: Text.ElideRight
            }

            Text {
                width: labelText.width
                text: rep.secondary
                horizontalAlignment: Text.AlignLeft
                font.family: "monospace"
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: rep.clicked()
    }
}
