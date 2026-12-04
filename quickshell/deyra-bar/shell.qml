import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.SystemTray

PanelWindow {
    id: root
    anchors { top: true; left: true; right: true }
    // Reserve the entire top strip; visual padding is internal, not layer margins.
    implicitHeight: 50
    exclusiveZone: implicitHeight
    color: "transparent"
    WlrLayershell.namespace: "deyra-bar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property string bin: Quickshell.env("HOME") + "/.local/bin/"
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"
    readonly property var moduleOrder: ["cpu", "memory", "disk", "custom/notification", "custom/language", "network", "pulseaudio", "brightness", "tray", "battery"]
    property var modules: ["custom/notification", "custom/language", "network", "pulseaudio", "brightness", "tray"]
    readonly property var orderedModules: moduleOrder.filter(key => modules.indexOf(key) !== -1)
    readonly property int edgePadding: 14
    readonly property int islandSpacing: 7
    property var stats: ({cpu: 0, ram: 0, battery: -1, batteryStatus: "", disk: 0, network: "offline", signal: 0, volume: -1, muted: false, brightness: -1, brightnessDevice: "", notifications: 0})
    property var workspaces: []
    property string layoutText: "Keyboard"
    property string layoutFlag: "⌨"
    readonly property string compactLayout: layoutText.replace(/\s*\([^)]*\)\s*$/, "").trim() || layoutText
    property string clockText: Qt.formatDateTime(new Date(), "HH:mm  ·  dd MMM")
    property color primary: "#d8a6c2"
    property color secondary: "#a6b5ec"
    property color tertiary: "#c5a5ef"
    property color surface: "#15151f"
    property color foreground: "#eef2ff"
    property real phase: 0
    readonly property color edge: phase < 1 ? blend(primary, secondary, phase)
        : phase < 2 ? blend(secondary, tertiary, phase - 1) : blend(tertiary, primary, phase - 2)

    property string sliderKind: ""
    property bool sliderMapped: false
    property bool sliderRevealed: false
    property real sliderCenter: 0
    property int requestedVolume: -1
    property int requestedBrightness: -1
    property int pendingVolume: -1
    property int pendingBrightness: -1
    property string pendingBrightnessDevice: ""
    readonly property int volumeValue: requestedVolume >= 0 ? requestedVolume : stats.volume
    readonly property int brightnessValue: requestedBrightness >= 0 ? requestedBrightness : (stats.brightness ?? -1)

    function toggleSlider(kind, island) {
        if (sliderMapped && sliderKind === kind && sliderRevealed) {
            closeSlider();
            return;
        }
        const point = island.mapToItem(null, island.width / 2, 0);
        sliderCenter = point.x;
        sliderKind = kind;
        sliderHide.stop();
        sliderMapped = true;
        sliderRevealed = true;
        sliderIdle.restart();
    }
    function closeSlider() {
        sliderIdle.stop();
        if (!sliderMapped) return;
        sliderRevealed = false;
        sliderHide.restart();
    }
    function setLevel(kind, raw) {
        const value = Math.max(kind === "brightness" ? 1 : 0, Math.min(100, Math.round(raw)));
        if (kind === "brightness") {
            if (!stats.brightnessDevice) return;
            requestedBrightness = value;
            pendingBrightness = value;
            pendingBrightnessDevice = stats.brightnessDevice;
            brightnessHold.restart();
        } else {
            requestedVolume = value;
            pendingVolume = value;
            volumeHold.restart();
        }
        if (!levelThrottle.running) levelThrottle.start();
        sliderIdle.restart();
    }
    function applyPending() {
        if (pendingVolume >= 0 && !volumeWriter.running) {
            volumeWriter.command = ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", pendingVolume + "%"];
            pendingVolume = -1;
            volumeWriter.running = true;
        }
        if (pendingBrightness >= 0 && !brightnessWriter.running) {
            brightnessWriter.command = ["brightnessctl", "-c", "backlight", "-d", pendingBrightnessDevice, "set", pendingBrightness + "%"];
            pendingBrightness = -1;
            brightnessWriter.running = true;
        }
    }

    Timer { id: levelThrottle; interval: 85; repeat: true; onTriggered: {
        root.applyPending();
        if (root.pendingVolume < 0 && root.pendingBrightness < 0) stop();
    } }
    Timer { id: volumeHold; interval: 2800; onTriggered: {
        if (volumeWriter.running || root.pendingVolume >= 0 || (root.sliderKind === "volume" && levelSlider.pressed)) restart();
        else root.requestedVolume = -1;
    } }
    Timer { id: brightnessHold; interval: 2800; onTriggered: {
        if (brightnessWriter.running || root.pendingBrightness >= 0 || (root.sliderKind === "brightness" && levelSlider.pressed)) restart();
        else root.requestedBrightness = -1;
    } }
    Process { id: volumeWriter; onExited: function(code, status) {
        if (code !== 0 && root.pendingVolume < 0) root.requestedVolume = -1;
        root.applyPending();
    } }
    Process { id: brightnessWriter; onExited: function(code, status) {
        if (code !== 0 && root.pendingBrightness < 0) root.requestedBrightness = -1;
        root.applyPending();
    } }
    Timer { id: sliderHide; interval: 185; onTriggered: {
        root.sliderMapped = false;
        root.sliderKind = "";
    } }
    Timer { id: sliderIdle; interval: 4500; onTriggered: {
        if (sliderHover.hovered || levelSlider.pressed) restart();
        else root.closeSlider();
    } }
    onOrderedModulesChanged: {
        if ((sliderKind === "volume" && !orderedModules.includes("pulseaudio")) ||
            (sliderKind === "brightness" && !orderedModules.includes("brightness"))) closeSlider();
    }

    // An independent anchored popup, not an enlarged exclusive-zone panel.
    PopupWindow {
        id: levelPopup
        anchor.window: root
        anchor.rect.x: Math.round(Math.max(8, Math.min(root.width - width - 8, root.sliderCenter - width / 2)))
        anchor.rect.y: root.height - 2
        width: 220
        height: 74
        color: "transparent"
        visible: root.sliderMapped
        onVisibleChanged: {
            if (!visible && root.sliderMapped && !sliderHide.running) {
                root.sliderMapped = false;
                root.sliderRevealed = false;
                root.sliderKind = "";
                sliderIdle.stop();
            }
        }
        Item {
            anchors.fill: parent
            clip: true
            Rectangle {
                id: sliderCard
                x: 2
                y: root.sliderRevealed ? 3 : -height - 2
                width: parent.width - 4
                height: 66
                opacity: root.sliderRevealed ? 1 : 0
                radius: 15
                color: root.surface
                border.color: root.edge
                border.width: 2
                Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 150 } }
                HoverHandler { id: sliderHover }
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        BarText { text: root.sliderKind === "brightness" ? "\uf185" : "\uf028"; font.family: "FontAwesome"; color: root.primary }
                        BarText { text: root.sliderKind === "brightness" ? "Brightness" : "Volume"; font.pixelSize: 11 }
                        Item { Layout.fillWidth: true }
                        BarText {
                            text: (root.sliderKind === "brightness" ? Math.max(0, root.brightnessValue) : Math.max(0, root.volumeValue)) + "%"
                            font.pixelSize: 11
                        }
                    }
                    Slider {
                        id: levelSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26
                        from: root.sliderKind === "brightness" ? 1 : 0
                        to: 100
                        stepSize: 1
                        enabled: root.sliderKind === "brightness" ? root.brightnessValue >= 0 : root.volumeValue >= 0
                        value: Math.max(from, Math.min(to, root.sliderKind === "brightness" ? root.brightnessValue : root.volumeValue))
                        onMoved: root.setLevel(root.sliderKind, value)
                        onPressedChanged: if (!pressed && root.sliderMapped) { root.applyPending(); sliderIdle.restart(); }
                        background: Rectangle {
                            x: levelSlider.leftPadding
                            y: levelSlider.topPadding + levelSlider.availableHeight / 2 - height / 2
                            width: levelSlider.availableWidth
                            height: 6
                            radius: 3
                            color: Qt.alpha(root.foreground, 0.18)
                            Rectangle {
                                width: parent.width * levelSlider.visualPosition
                                height: parent.height
                                radius: 3
                                color: root.primary
                            }
                        }
                        handle: Rectangle {
                            x: levelSlider.leftPadding + levelSlider.visualPosition * (levelSlider.availableWidth - width)
                            y: levelSlider.topPadding + levelSlider.availableHeight / 2 - height / 2
                            width: 14; height: 14; radius: 7
                            color: root.foreground
                            border.color: root.primary
                            border.width: 1
                        }
                    }
                }
            }
        }
    }

    function blend(a, b, t) {
        return Qt.rgba(a.r + (b.r-a.r)*t, a.g + (b.g-a.g)*t, a.b + (b.b-a.b)*t, 1);
    }
    function run(command) { Quickshell.execDetached(command); }
    function helper(name) { run([bin + name]); }
    function reloadSettings() { settings.running = false; settings.running = true; }
    function reloadPalette() { palette.running = false; palette.running = true; }
    function workspaceEvent(line) {
        try {
            const e = JSON.parse(line);
            if (e.WorkspacesChanged) {
                workspaces = e.WorkspacesChanged.workspaces.sort((a,b) => a.idx-b.idx);
            } else if (e.WorkspaceActivated) {
                const state = e.WorkspaceActivated;
                const current = workspaces.find(w => w.id === state.id);
                if (!current) return;
                workspaces = workspaces.map(w => Object.assign({}, w, {
                    is_active: w.output === current.output ? w.id === state.id : w.is_active,
                    is_focused: state.focused ? w.id === state.id : w.is_focused
                }));
            }
        } catch (error) {}
    }
    IpcHandler {
        target: "deyraBar"
        function ready(): bool { return true; }
        function reloadSettings(): void { root.reloadSettings(); }
        function reloadPalette(): void { root.reloadPalette(); }
    }
    Component.onCompleted: {
        reloadSettings();
        reloadPalette();
        telemetry.running = true;
        layoutStream.running = true;
        workspaceStream.running = true;
    }
    // A single shared animated color drives every island; no CSS reload.
    NumberAnimation on phase {
        from: 0; to: 3; duration: 18000; loops: Animation.Infinite
        running: true
    }
    Behavior on primary { ColorAnimation { duration: 450 } }
    Behavior on secondary { ColorAnimation { duration: 450 } }
    Behavior on tertiary { ColorAnimation { duration: 450 } }
    Behavior on surface { ColorAnimation { duration: 450 } }
    Behavior on foreground { ColorAnimation { duration: 450 } }

    Timer { interval: 1000; repeat: true; running: true; onTriggered: root.clockText = Qt.formatDateTime(new Date(), "HH:mm  ·  dd MMM") }
    Process {
        id: settings
        command: [root.bin + "deyra-bar-settings", "get"]
        stdout: StdioCollector { onStreamFinished: {
            try { const p = JSON.parse(text); if (Array.isArray(p["modules-right"])) root.modules = p["modules-right"]; } catch (error) {}
        } }
    }
    Process {
        id: palette
        command: ["cat", root.configHome + "/deyra-shell/colors.json"]
        stdout: StdioCollector { onStreamFinished: {
            try {
                const p = JSON.parse(text);
                root.primary = p.primary || root.primary;
                root.secondary = p.secondary || root.secondary;
                root.tertiary = p.tertiary || p.primary || root.tertiary;
                root.surface = p.background || root.surface;
                root.foreground = p.foreground || root.foreground;
            } catch (error) {}
        } }
    }
    FileView {
        path: root.configHome + "/deyra-shell/colors.json"
        watchChanges: true
        onFileChanged: { reload(); root.reloadPalette(); }
    }
    Process {
        id: telemetry
        command: [root.bin + "deyra-bar-stats"]
        stdout: SplitParser { onRead: function(line) { try { root.stats = JSON.parse(line); } catch (error) {} } }
        onExited: telemetryRetry.restart()
    }
    Timer { id: telemetryRetry; interval: 3000; onTriggered: telemetry.running = true }
    Process {
        id: layoutStream
        command: [root.bin + "deyra-layout"]
        stdout: SplitParser { onRead: function(line) {
            try { const p = JSON.parse(line); root.layoutFlag = p.flag || "⌨"; root.layoutText = p.name || "Keyboard"; } catch (error) {}
        } }
        onExited: layoutRetry.restart()
    }
    Timer { id: layoutRetry; interval: 3000; onTriggered: layoutStream.running = true }
    Process {
        id: workspaceStream
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-compositor", "msg", "--json", "event-stream"]
        stdout: SplitParser { onRead: function(line) { root.workspaceEvent(line); } }
        onExited: workspaceRetry.restart()
    }
    Timer { id: workspaceRetry; interval: 3000; onTriggered: workspaceStream.running = true }

    component Island: Rectangle {
        id: island
        property alias content: body.data
        property string hint: ""
        signal clicked(int button)
        implicitWidth: body.implicitWidth + 20
        implicitHeight: 32
        radius: 16
        color: hit.containsMouse ? Qt.lighter(root.surface, 1.3) : Qt.alpha(root.surface, 0.94)
        border.width: 2
        border.color: root.edge
        Behavior on color { ColorAnimation { duration: 120 } }
        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function(mouse) { island.clicked(mouse.button); }
        }
        RowLayout { id: body; anchors.centerIn: parent; spacing: 5 }
    }
    component BarText: Text {
        color: root.foreground
        font.family: "JetBrains Mono"
        font.pixelSize: 12
        font.weight: Font.DemiBold
        verticalAlignment: Text.AlignVCenter
    }
    component Gauge: Item {
        id: gauge
        property real value: 0
        implicitWidth: 26
        implicitHeight: 26
        property real smoothValue: value
        Behavior on smoothValue { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
        onSmoothValueChanged: arc.requestPaint()
        Connections { target: root; function onPrimaryChanged() { arc.requestPaint(); } function onForegroundChanged() { arc.requestPaint(); } }
        Canvas {
            id: arc
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0,0,width,height);
                ctx.lineWidth = 2.4;
                ctx.lineCap = "round";
                ctx.strokeStyle = Qt.alpha(root.foreground, 0.18);
                ctx.beginPath(); ctx.arc(width/2,height/2,width/2-2,0,Math.PI*2); ctx.stroke();
                const fraction = Math.max(0, Math.min(1, gauge.smoothValue / 100));
                if (fraction > 0) {
                    ctx.strokeStyle = root.primary;
                    ctx.beginPath(); ctx.arc(width/2,height/2,width/2-2,-Math.PI/2,-Math.PI/2 + Math.PI*2*fraction); ctx.stroke();
                }
            }
        }
        Text {
            font.family: "JetBrains Mono"
            anchors.centerIn: parent
            text: Math.round(gauge.value) + "%"
            color: root.foreground
            font.pixelSize: 8
            font.weight: Font.DemiBold
        }
    }

    Row {
        id: leftGroup
        anchors.left: parent.left
        anchors.leftMargin: root.edgePadding
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.islandSpacing
        Island {
            hint: "Applications"
            onClicked: root.helper("deyra-launcher")
            content: BarText { text: "\uf002"; font.family: "FontAwesome"; font.pixelSize: 16 }
        }
        Island {
            visible: root.workspaces.length > 0
            content: Repeater {
                model: root.workspaces.filter(w => !root.screen || !w.output || w.output === root.screen.name)
                delegate: Rectangle {
                    required property var modelData
                    implicitWidth: 22; implicitHeight: 22
                    radius: 11
                    color: modelData.is_focused ? Qt.alpha(root.primary, 0.30) : "transparent"
                    BarText { anchors.centerIn: parent; text: modelData.is_active ? "●" : "○"; opacity: modelData.is_active ? 1 : 0.6 }
                    MouseArea { anchors.fill: parent; onClicked: root.run([Quickshell.env("HOME") + "/.local/bin/deyra-compositor", "msg","action","focus-workspace",String(modelData.idx)]) }
                }
            }
        }
    }
    Island {
        id: clockIsland
        anchors.verticalCenter: parent.verticalCenter
        // Keep the clock centered when possible, but never overlap either group.
        readonly property real minX: leftGroup.x + leftGroup.width + root.islandSpacing
        readonly property real maxX: rightGroup.x - root.islandSpacing - width
        x: Math.max(minX, Math.min((parent.width - width) / 2, maxX))
        visible: maxX >= minX
        hint: "Control Center"
        onClicked: root.helper("deyra-dashboard")
        content: BarText { text: "◷  " + root.clockText }
    }
    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: root.edgePadding
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.islandSpacing
        Repeater {
            model: root.orderedModules
            delegate: Loader {
                required property string modelData
                active: (modelData !== "battery" || root.stats.battery >= 0) && (modelData !== "brightness" || root.brightnessValue >= 0)
                visible: active && item !== null && (modelData !== "tray" || SystemTray.items.values.length > 0)
                sourceComponent: {
                    switch (modelData) {
                    case "custom/notification": return notifications;
                    case "custom/language": return language;
                    case "network": return network;
                    case "pulseaudio": return volume;
                    case "brightness": return brightness;
                    case "tray": return tray;
                    case "cpu": return cpuGauge;
                    case "memory": return ramGauge;
                    case "battery": return battery;
                    case "disk": return disk;
                    default: return null;
                    }
                }
            }
        }
    }
    Component { id: notifications; Island {
        hint: "Notifications: left history / right Do Not Disturb"
        onClicked: function(button) { root.run(button === Qt.RightButton ? ["dunstctl","set-paused","toggle"] : ["dunstctl","history-pop"]); }
        content: BarText { text: "\uf0f3  " + root.stats.notifications; font.family: "FontAwesome" }
    } }
    Component { id: language; Island {
        hint: root.layoutText + " · Click to switch layout"
        onClicked: root.run([Quickshell.env("HOME") + "/.local/bin/deyra-compositor", "msg","action","switch-layout","next"])
        content: [
            Text { text: root.layoutFlag; font.family: "Noto Color Emoji"; font.pixelSize: 15 },
            BarText { text: root.compactLayout; elide: Text.ElideRight; Layout.maximumWidth: 90 }
        ]
    } }
    Component { id: network; Island {
        hint: "Network"
        onClicked: root.helper("deyra-wifi")
        content: [
            BarText { font.family: "FontAwesome"; text: root.stats.network === "wifi" ? "\uf1eb" : root.stats.network === "lan" ? "\uf0ac" : "\uf071" },
            BarText { text: root.stats.network === "wifi" ? root.stats.signal + "%" : root.stats.network === "lan" ? "LAN" : "offline" }
        ]
    } }
    Component { id: volume; Island {
        id: volumeIsland
        onClicked: function(button) {
            if (button === Qt.RightButton) root.run(["wpctl","set-mute","@DEFAULT_AUDIO_SINK@","toggle"]);
            else root.toggleSlider("volume", volumeIsland);
        }
        content: [
            BarText { font.family: "FontAwesome"; text: root.stats.muted ? "\uf026" : "\uf028" },
            BarText { text: root.stats.muted ? "muted" : root.volumeValue < 0 ? "—" : root.volumeValue + "%" }
        ]
    } }
    Component { id: brightness; Island {
        id: brightnessIsland
        onClicked: root.toggleSlider("brightness", brightnessIsland)
        content: [
            BarText { font.family: "FontAwesome"; text: "\uf185" },
            BarText { text: root.brightnessValue + "%" }
        ]
    } }
    Component { id: cpuGauge; Island {
        hint: "CPU usage"
        content: [BarText { text: "CPU"; font.pixelSize: 9 }, Gauge { value: root.stats.cpu }]
    } }
    Component { id: ramGauge; Island {
        hint: "RAM usage"
        content: [BarText { text: "RAM"; font.pixelSize: 9 }, Gauge { value: root.stats.ram }]
    } }
    Component { id: battery; Island {
        hint: "Battery " + root.stats.batteryStatus
        content: [BarText { text: root.stats.batteryStatus === "Charging" ? "BAT+" : "BAT"; font.pixelSize: 10 }, Gauge { value: root.stats.battery }]
    } }
    Component { id: disk; Island {
        hint: "Root filesystem"
        content: [BarText { text: "DISK"; font.pixelSize: 10 }, Gauge { value: root.stats.disk }]
    } }
    Component { id: tray; Island {
        visible: SystemTray.items.values.length > 0
        content: Repeater {
            model: SystemTray.items
            delegate: Item {
                id: entry
                required property var modelData
                implicitWidth: 19; implicitHeight: 22
                Image { anchors.centerIn: parent; width: 17; height: 17; source: entry.modelData.icon; fillMode: Image.PreserveAspectFit }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: function(mouse) {
                        if ((mouse.button === Qt.RightButton || entry.modelData.onlyMenu) && entry.modelData.hasMenu) {
                            const pos = entry.mapToItem(null, 0, entry.height);
                            entry.modelData.display(root, Math.round(pos.x), Math.round(pos.y));
                        } else if (mouse.button === Qt.MiddleButton) entry.modelData.secondaryActivate();
                        else entry.modelData.activate();
                    }
                }
            }
        }
    } }
}
