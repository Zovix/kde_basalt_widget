import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: page

    // Plasma's config dialog binds cfg_<key> aliases to contents/config/main.xml.
    property alias cfg_runScript: runScript.text
    property alias cfg_port: port.value

    PlasmaComponents.TextField {
        id: runScript
        Kirigami.FormData.label: "Run script:"
        placeholderText: "/home/you/Builds/basalt/run-inkling2.sh"
    }

    PlasmaComponents.Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        opacity: 0.7
        text: "The script is exec'd when you press Start; the spawned process is "
            + "the Basalt server itself, so the widget can stop it again with SIGTERM."
    }

    PlasmaComponents.SpinBox {
        id: port
        Kirigami.FormData.label: "Port:"
        from: 1
        to: 65535
        editable: true
        validator: IntValidator {
            bottom: 1
            top: 65535
        }
    }

    PlasmaComponents.Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        opacity: 0.7
        text: "Metrics are polled from http://127.0.0.1:" + port.value + "/metrics every 2 s."
    }
}
