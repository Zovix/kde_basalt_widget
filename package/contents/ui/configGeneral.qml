import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Qt.labs.folderlistmodel
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: page

    // Plasma's config dialog binds cfg_<key> aliases to contents/config/main.xml.
    // Aliases must target a child element's property, so the two Selection
    // values are stored on a tiny proxy.
    property alias cfg_installPath: installPathField.text
    property alias cfg_runScriptName: proxy.value
    property alias cfg_port: port.value

    Item {
        id: proxy
        property string value: ""
    }

    // Lists run-*.sh files directly inside the install path.
    FolderListModel {
        id: scriptsModel
        folder: installPathField.text !== "" ? "file://" + installPathField.text : ""
        nameFilters: ["run-*.sh"]
        showDirs: false
        showDotAndDotDot: false
        showHidden: false
        sortField: FolderListModel.Name

        onStatusChanged: reconcileSelection()
    }

    function reconcileSelection() {
        // The model loads asynchronously (Loading -> Ready); only act on a
        // finished load, otherwise the saved selection is lost before the
        // scripts are actually listed.
        if (scriptsModel.status !== FolderListModel.Ready) {
            return
        }
        if (proxy.value === "") {
            return
        }
        for (let i = 0; i < scriptsModel.count; ++i) {
            if (scriptsModel.get(i, "fileName") === proxy.value) {
                scriptCombo.currentIndex = i
                return
            }
        }
        // Saved script no longer exists in this directory.
        scriptCombo.currentIndex = -1
        proxy.value = ""
    }

    function fileUrlToPath(url) {
        // selectedFolder is a QUrl; strip the scheme for round-tripping
        // back into the text field.
        return url.toString().replace(/^file:\/\//, "")
    }

    // ---- install path ----
    RowLayout {
        Layout.fillWidth: true
        Kirigami.FormData.label: "Install path:"
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents.TextField {
            id: installPathField
            Layout.fillWidth: true
            placeholderText: "/home/you/Builds/basalt"
        }
        PlasmaComponents.Button {
            text: "Browse…"
            onClicked: {
                if (installPathField.text !== "") {
                    folderPicker.currentFolder = "file://" + installPathField.text
                }
                folderPicker.open()
            }
        }
    }

    FolderDialog {
        id: folderPicker
        title: "Select Basalt install directory"
        onAccepted: {
            installPathField.text = fileUrlToPath(selectedFolder)
        }
    }

    PlasmaComponents.Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        opacity: 0.7
        text: "Directory that contains the Basalt run scripts (run-*.sh)."
    }

    // ---- run script drop-down ----
    PlasmaComponents.ComboBox {
        id: scriptCombo
        Kirigami.FormData.label: "Default run script:"
        model: scriptsModel
        textRole: "fileName"
        currentIndex: -1
        onCurrentTextChanged: {
            if (currentText !== proxy.value) {
                proxy.value = currentText
            }
        }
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
