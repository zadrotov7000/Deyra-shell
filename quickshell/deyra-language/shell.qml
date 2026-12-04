import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root
    anchors.bottom: true
    margins.bottom: 96
    implicitWidth: 250
    implicitHeight: 116
    visible: root.mapped
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "deyra-language-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    property var layouts: []
    property int currentIndex: -1
    property string layoutName: ""
    property string shortName: ""
    property string flagName: ""
    property bool mapped: false
    property bool revealed: false
    property color backgroundColor: "#151219"
    property color foregroundColor: "#f5f0f5"
    property color accentColor: "#d8a6c2"

    function handleEvent(line) {
        try {
            const data = JSON.parse(line);
            if (!data.name || !Number.isInteger(data.index)) return;
            const changed = currentIndex >= 0 && (currentIndex !== data.index || layoutName !== data.name);
            currentIndex = data.index;
            layoutName = data.name;
            flagName = data.flag || "⌨";
            shortName = data.code ? data.code.toUpperCase() : "";
            if (!changed) return;
            hideWindow.stop();
            mapped = true;
            revealed = true;
            dismiss.restart();
            if (!palette.running) palette.running = true;
        } catch (error) {}
    }

    Component.onCompleted: {
        events.running = true;
        palette.running = true;
    }

    Process {
        id: events
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-layout"]
        stdout: SplitParser {
            onRead: function(line) { root.handleEvent(line); }
        }
        onExited: {
            root.currentIndex = -1;
            root.layouts = [];
            reconnect.restart();
        }
    }

    Timer {
        id: reconnect
        interval: 3000
        repeat: false
        onTriggered: events.running = true
    }

    Process {
        id: palette
        command: ["cat", (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/deyra-shell/colors.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    root.backgroundColor = p.surface || p.background || root.backgroundColor;
                    root.foregroundColor = p.foreground || root.foregroundColor;
                    root.accentColor = p.primary || root.accentColor;
                } catch (error) {}
            }
        }
    }

    Timer {
        id: dismiss
        interval: 1050
        repeat: false
        onTriggered: {
            root.revealed = false;
            hideWindow.restart();
        }
    }

    Timer {
        id: hideWindow
        interval: 190
        repeat: false
        onTriggered: root.mapped = false
    }

    Rectangle {
        width: parent.width - 12
        height: parent.height - 16
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.revealed ? 4 : 12
        opacity: root.revealed ? 1 : 0
        radius: 22
        color: root.backgroundColor
        border.color: root.accentColor
        border.width: 2

        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        Column {
            anchors.centerIn: parent
            width: parent.width - 24
            spacing: 5
            Text {
                width: parent.width
                text: root.flagName + (root.shortName ? "  " + root.shortName : "")
                font.family: "Noto Color Emoji"
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 33
                font.bold: true
                color: root.accentColor
            }
            Text {
                font.family: "Manrope"
                width: parent.width
                text: root.layoutName
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                font.pixelSize: 13
                color: root.foregroundColor
            }
        }
    }
}
