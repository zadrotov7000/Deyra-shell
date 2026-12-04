import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

FloatingWindow {
    id: root
    title: "Deyra · GitHub Style Importer"
    implicitWidth: 620
    implicitHeight: 510
    color: "#171b24"
    property var candidates: []
    property string report: "Paste a public GitHub repository URL."
    property string scannedUrl: ""
    property string action: ""
    function run(mode, path) {
        if (worker.running) return;
        action = mode;
        let args = [Quickshell.env("HOME") + "/.local/bin/deyra-style-importer", mode];
        if (mode === "inspect") {
            scannedUrl = repo.text.trim();
            candidates = [];
            args.push(scannedUrl);
        } else if (mode === "apply") {
            args.push(scannedUrl);
            args.push(path);
        }
        report = "Working…";
        worker.command = args;
        worker.running = true;
    }
    Process {
        id: worker
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.error) { root.report = data.error; return; }
                    if (data.candidates) root.candidates = data.candidates;
                    let message = data.message;
                    if (data.components) {
                        for (const role in data.components)
                            message += "\n\n" + role.toUpperCase() + "\n" + data.components[role].join("\n");
                    }
                    root.report = message;
                    if (root.action !== "inspect")
                        Quickshell.execDetached(["quickshell", "--config", "deyra-bar", "ipc", "call", "deyraBar", "reloadPalette"]);
                } catch (e) { root.report = "Importer returned invalid data."; }
            }
        }
        onExited: function(code, status) {
            if (root.report === "Working…") root.report = "Importer stopped (exit " + code + ").";
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12
        Label { text: "GITHUB STYLE IMPORTER  /  BETA"; color: "#95c7ff"; font.pixelSize: 19; font.bold: true }
        Label { text: "Analyze components and import static colors. No foreign scripts are run."; color: "#c5cbd6"; wrapMode: Text.Wrap; Layout.fillWidth: true }
        RowLayout {
            Layout.fillWidth: true
            TextField { id: repo; Layout.fillWidth: true; placeholderText: "https://github.com/owner/repository"; enabled: !worker.running }
            Button { text: "Analyze"; enabled: !worker.running && repo.text.trim().length > 0; onClicked: root.run("inspect", "") }
        }
        ComboBox {
            id: palette
            Layout.fillWidth: true
            model: root.candidates
            textRole: "path"
            enabled: !worker.running && count > 0
        }
        RowLayout {
            Button { text: "Apply palette"; enabled: !worker.running && palette.currentIndex >= 0 && repo.text.trim() === root.scannedUrl; onClicked: root.run("apply", root.candidates[palette.currentIndex].path) }
            Button { text: "Restore original"; enabled: !worker.running; onClicked: root.run("restore", "") }
            Item { Layout.fillWidth: true }
            BusyIndicator { running: worker.running; visible: running; implicitWidth: 28; implicitHeight: 28 }
        }
        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            TextArea { text: root.report; readOnly: true; wrapMode: TextEdit.Wrap; color: "#e1e6f0"; selectByMouse: true; background: Rectangle { color: "#202632"; radius: 8 } }
        }
        Button { text: "Close"; Layout.alignment: Qt.AlignRight; onClicked: Qt.quit() }
    }
}
