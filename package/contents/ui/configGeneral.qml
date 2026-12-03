import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Qt.labs.folderlistmodel
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

// KCM.SimpleKCM is the padded, scrollable page root KDE intends for a settings
// page: Kirigami.FormLayout itself has no margin or padding properties at all,
// so as the root it would paint its first row flush against the dialog's title
// bar.
KCM.SimpleKCM {
    id: page

    // Plasma's config dialog binds cfg_<key> aliases to contents/config/main.xml.
    // The Selection values live on plain properties of the page root — a child
    // Item used to hold them would be laid out as an extra (empty) form row.
    property alias cfg_installPath: installPathField.text
    property alias cfg_runScriptName: page.runScriptNameValue
    property alias cfg_port: port.value

    // Stored run script, filename only (e.g. "run-inkling2.sh").
    property string runScriptNameValue: ""

    property string installPathTrimmed: installPathField.text.trim()

    // FolderListModel falls back to the process' current directory when its
    // `folder` is empty or cannot be resolved (verified: an empty or bogus
    // folder reports Ready with the CWD entries), so a script listing only
    // means anything for an absolute install path.
    readonly property bool installPathUsable: page.installPathTrimmed.startsWith("/")

    // Breathing room. SimpleKCM only contributes its 6 px Breeze margin, and a
    // Kirigami.FormLayout has no margins of its own (Layout.* attached
    // properties are inert too — its content parent is a plain Item), so the
    // insets live on this wrapper's anchors.
    readonly property int topPad: Kirigami.Units.gridUnit
    readonly property int sidePad: Kirigami.Units.largeSpacing

    function reconcileSelection() {
        // The model loads asynchronously (Loading -> Ready); only act on a
        // finished load, otherwise the saved selection is lost before the
        // scripts are actually listed.
        if (scriptsModel.status !== FolderListModel.Ready || !page.installPathUsable) {
            return
        }
        if (page.runScriptNameValue === "") {
            return
        }
        for (let i = 0; i < scriptsModel.count; ++i) {
            if (scriptsModel.get(i, "fileName") === page.runScriptNameValue) {
                scriptCombo.currentIndex = i
                return
            }
        }
        // Saved script no longer exists in this directory.
        scriptCombo.currentIndex = -1
        page.runScriptNameValue = ""
    }

    function fileUrlToPath(url) {
        // selectedFolder is a file URL. Percent-decode it rather than just
        // dropping the scheme: Qt hands e.g. a folder named "build#1" over as
        // file:///…/build%231, and storing that verbatim gives a path that does
        // not exist. Non-file: URLs are passed through untouched.
        const s = url.toString()
        if (!s.startsWith("file:///")) {
            return s
        }
        try {
            return decodeURIComponent(s.slice("file://".length))
        } catch (e) {
            // Malformed escape sequence: fall back to the raw form.
            return s.slice("file://".length)
        }
    }

    Item {
        id: insets
        implicitWidth: form.implicitWidth + 2 * page.sidePad
        implicitHeight: form.implicitHeight + page.topPad + page.sidePad
        anchors.fill: parent
        anchors.topMargin: page.topPad
        anchors.leftMargin: page.sidePad
        anchors.rightMargin: page.sidePad
        anchors.bottomMargin: page.sidePad

        Kirigami.FormLayout {
            id: form
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top

            // Lists run-*.sh files directly inside the install path.
            FolderListModel {
                id: scriptsModel
                folder: page.installPathUsable ? "file://" + page.installPathTrimmed : ""
                nameFilters: ["run-*.sh"]
                showDirs: false
                showDotAndDotDot: false
                showHidden: false
                sortField: FolderListModel.Name

                onStatusChanged: page.reconcileSelection()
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
                        if (page.installPathUsable) {
                            folderPicker.currentFolder = "file://" + page.installPathTrimmed
                        }
                        folderPicker.open()
                    }
                }
            }

            FolderDialog {
                id: folderPicker
                title: "Select Basalt install directory"
                onAccepted: {
                    installPathField.text = page.fileUrlToPath(selectedFolder)
                }
            }

            // Nothing expands ~ and a relative path would be resolved against
            // plasmashell's own working directory, so require an absolute one and
            // say so while it is being typed (Start reports the precise reason
            // otherwise).
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                color: Kirigami.Theme.negativeTextColor
                visible: text.length > 0
                text: {
                    const p = page.installPathTrimmed
                    if (p.length === 0 || page.installPathUsable) {
                        return ""
                    }
                    return "Must be an absolute path (no ~ or relative paths), "
                        + "e.g. /home/you/Builds/basalt."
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
                // No model while the path is unusable: the folder model would
                // otherwise list the process' current directory.
                model: page.installPathUsable ? scriptsModel : null
                textRole: "fileName"
                currentIndex: -1
                onCurrentTextChanged: {
                    if (currentText !== page.runScriptNameValue) {
                        page.runScriptNameValue = currentText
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
    }
}
