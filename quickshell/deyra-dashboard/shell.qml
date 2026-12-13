import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: root
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "deyra-control-center"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    focusable: true

    property string clockText: Qt.formatDateTime(new Date(), "HH:mm:ss")
    property string dateText: Qt.formatDateTime(new Date(), "dddd, d MMMM yyyy")
    property string shortDate: Qt.formatDateTime(new Date(), "ddd, d MMM")
    property string weatherRegion: "Detecting region…"
    property string weatherTemperature: "—"
    property string weatherDescription: "Weather unavailable"
    property string feelsLike: "—"
    property string windText: "—"
    property string humidityText: "—"
    property string cloudText: "—"
    property var forecast: []
    property string systemInfo: "Loading system information…"
    property string networkInfo: "Offline"
    property string bluetoothInfo: "Bluetooth unavailable"
    property string mediaInfo: "No active player"
    property string volumeText: "—"
    property real volumeLevel: 0.5
    property int brightnessLevel: 50
    property bool brightnessAvailable: false
    property string profileAvatar: ""
    property int profileAvatarRevision: 0
    property real panelOffset: -1000
    property bool closing: false
    readonly property string performanceHelper: Quickshell.env("HOME") + "/.local/bin/deyra-performance-mode"
    property bool performanceKnown: false
    property bool performanceEnabled: false
    property string performanceMessage: ""
    property string pendingRegion: ""
    property var barModules: []
    property var barSelection: ({})
    property string barStatus: ""
    property int activeTab: 0
    property var systemState: ({radios: {wifi: null, bluetooth: null, wwan: null}, profiles: [], profile: "", battery: [], airplane: false, airplaneComplete: false, profileInstalled: false})
    property var wifiNetworks: []
    property string wifiStatus: "Select System to load networks."
    property string controlStatus: ""
    property bool requestRescan: false
    property var systemCommand: []
    property var wifiTarget: null
    property var wifiConnectCommand: []
    readonly property string systemHelper: Quickshell.env("HOME") + "/.local/bin/deyra-system"
    readonly property bool systemBusy: systemAction.running || wifiConnect.running

    readonly property string riceUpdater: Quickshell.env("HOME") + "/.local/bin/deyra-shell-updater"
    property double riceUpdateStarted: 0
    property string riceUpdateState: "idle"
    property string riceUpdateMessage: "Check GitHub for updates."
    readonly property bool riceUpdateBusy: riceUpdateState === "checking" || riceUpdateState === "updating"

    readonly property string systemUpdater: Quickshell.env("HOME") + "/.local/bin/deyra-system-updater"
    property string packageUpdateState: "idle"
    property string packageUpdateMessage: "Check for system updates."
    property int packageUpdateProgress: -1
    property var packageUpdateList: []
    property string packageUpdateLog: ""
    property double packageUpdateStarted: 0

    function readPackageUpdate() {
        if (!packageUpdateProcess.running) packageUpdateProcess.running = true;
    }

    function launchPackageUpdate(action) {
        if (root.packageUpdateState === "busy" || root.packageUpdateState === "unsupported" || root.riceUpdateBusy) return;
        root.packageUpdateStarted = Date.now();
        root.packageUpdateState = "busy";
        root.packageUpdateMessage = action === "check" ? "Checking updates…" : "Preparing updates…";
        root.packageUpdateProgress = -1;
        Quickshell.execDetached([systemUpdater, action]);
    }

    function readRiceUpdate(action) {
        if (riceUpdateProcess.running) return;
        riceUpdateProcess.command = [riceUpdater, action];
        if (action === "check") {
            riceUpdateState = "checking";
            riceUpdateMessage = "Checking GitHub…";
        }
        riceUpdateProcess.running = true;
    }

    function startRiceUpdate() {
        if (riceUpdateBusy || riceUpdateProcess.running || riceUpdateState !== "available" || packageUpdateState === "busy") return;
        riceUpdateState = "updating";
        riceUpdateMessage = "Updating rice…";
        riceUpdateStarted = Date.now();
        Quickshell.execDetached([riceUpdater, "update"]);
    }

    function reloadSystem(rescan) {
        if (rescan) requestRescan = true;
        if (!systemStatus.running && !systemBusy && !wifiScan.running)
            systemStatus.running = true;
    }

    function scanWifi(rescan) {
        if (wifiScan.running || systemBusy) return;
        if (systemState.radios.wifi !== true || systemState.airplane) {
            wifiNetworks = [];
            wifiStatus = systemState.airplane ? "Airplane mode enabled" :
                         systemState.radios.wifi === false ? "Wi-Fi is off" : "Wi-Fi unavailable";
            return;
        }
        wifiStatus = rescan ? "Scanning nearby networks…" : "Updating networks…";
        wifiScan.command = [systemHelper, rescan ? "scan" : "networks"];
        wifiScan.running = true;
    }

    function changeSystem(args) {
        if (systemBusy || systemStatus.running || wifiScan.running) return;
        controlStatus = "Applying settings…";
        systemCommand = [systemHelper].concat(args);
        systemAction.running = true;
    }

    function selectWifi(network) {
        if (systemBusy || wifiScan.running || systemStatus.running || network.connected) return;
        wifiTarget = network;
        if (network.secured) {
            wifiPassword.text = "";
            wifiPasswordDialog.open();
        } else {
            connectWifi("");
        }
    }

    function connectWifi(password) {
        if (!wifiTarget || systemBusy) return;
        const args = ["nmcli", "--wait", "25", "device", "wifi", "connect", wifiTarget.ssid];
        if (password.length) args.push("password", password);
        wifiConnectCommand = args;
        wifiStatus = "Connecting…";
        wifiConnect.running = true;
    }
    property var wallpaperItems: []
    property string wallpaperStatus: ""
    property string wallpaperOperation: ""
    property string wallpaperPath: ""
    property string previewPath: ""
    property string previewUrl: ""
    property var previewPalette: ({})
    property string previewStatus: ""
    property bool previewImport: true

    function showWallpaperPreview(path, url, importing) {
        if (wallPreview.running || wallAction.running || wallRead.running) return;
        previewPath = path;
        previewUrl = url;
        previewImport = importing;
        previewPalette = ({});
        previewStatus = "Analyzing image with Matugen…";
        wallpaperPreviewDialog.open();
        wallPreview.running = true;
    }
    property string browsePath: Quickshell.env("HOME")
    property string browseParent: Quickshell.env("HOME")
    property var browseItems: []
    property string browseStatus: ""

    function switchTab(index) {
        activeTab = index;
        if (index === 1) {
            reloadSystem(true);
            readRiceUpdate("status");
            readPackageUpdate();
        }
        if (index === 2 && !wallRead.running) wallRead.running = true;
        if (index === 3 && !barRead.running && !barSave.running) {
            barStatus = "Choose which modules to show.";
            barRead.running = true;
        }
    }

    function wallpaperAction(operation, path) {
        if (wallAction.running || wallRead.running) return;
        wallpaperOperation = operation;
        wallpaperPath = path;
        wallpaperStatus = "Working…";
        wallAction.running = true;
    }

    function browseFolder(path) {
        if (wallBrowse.running) return;
        browsePath = path;
        browseStatus = "Loading folder…";
        wallBrowse.running = true;
    }

    property color bg: "#111014"
    property color surface: "#211e25"
    property color surfaceHigh: "#302b35"
    property color fg: "#f4f0f5"
    property color muted: "#aaa1ae"
    property color accent: "#d8a6c2"
    property color accentForeground: "#241823"

    property var monthCursor: new Date(new Date().getFullYear(), new Date().getMonth(), 1)
    property int selectedDay: new Date().getDate()
    property var calendarCells: buildCalendar()

    function buildCalendar() {
        const first = new Date(monthCursor.getFullYear(), monthCursor.getMonth(), 1);
        const offset = (first.getDay() + 6) % 7;
        const days = new Date(monthCursor.getFullYear(), monthCursor.getMonth() + 1, 0).getDate();
        const cells = [];
        for (let i = 0; i < 42; i++) {
            const day = i - offset + 1;
            cells.push(day > 0 && day <= days ? day : 0);
        }
        return cells;
    }

    function shiftMonth(amount) {
        monthCursor = new Date(monthCursor.getFullYear(), monthCursor.getMonth() + amount, 1);
        calendarCells = buildCalendar();
    }

    function refresh() {
        stats.running = false; stats.running = true;
        network.running = false; network.running = true;
        bluetooth.running = false; bluetooth.running = true;
        media.running = false; media.running = true;
        audio.running = false; audio.running = true;
        brightness.running = false; brightness.running = true;
    }

    function loadWeather() {
        weatherProcess.running = false;
        weatherProcess.running = true;
    }

    function closePanel() {
        if (closing) return;
        closing = true;
        closeAnimation.start();
    }

    // Win+Shift+Space and the Waybar clock call the same animated close.
    IpcHandler {
        target: "deyraControlCenter"
        function close(): void { root.closePanel(); }
        function ready(): bool { return true; }
    }

    Component.onCompleted: {
        paletteProcess.running = true;
        avatarRead.running = true;
        regionProcess.running = true;
        performanceRead.running = true;
        refresh();
        panelOffset = -panel.height;
        panel.opacity = 0;
        openAnimation.start();
    }

    ParallelAnimation {
        id: openAnimation
        NumberAnimation { target: root; property: "panelOffset"; to: 0; duration: 520; easing.type: Easing.OutCubic }
        NumberAnimation { target: panel; property: "opacity"; to: 1; duration: 420; easing.type: Easing.OutCubic }
    }

    ParallelAnimation {
        id: closeAnimation
        NumberAnimation { target: root; property: "panelOffset"; to: -panel.height; duration: 380; easing.type: Easing.InCubic }
        NumberAnimation { target: panel; property: "opacity"; to: 0; duration: 300; easing.type: Easing.InCubic }
        onFinished: Qt.quit()
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            root.clockText = Qt.formatDateTime(new Date(), "HH:mm:ss");
            root.dateText = Qt.formatDateTime(new Date(), "dddd, d MMMM yyyy");
            root.shortDate = Qt.formatDateTime(new Date(), "ddd, d MMM");
        }
    }
    Timer {
        interval: 15000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
    Timer {
        interval: 600000
        running: true
        repeat: true
        onTriggered: root.loadWeather()
    }

    Process {
        id: paletteProcess
        command: ["cat", (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/deyra-shell/colors.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    root.bg = p.background;
                    root.surface = p.surface;
                    root.surfaceHigh = p.surface_variant;
                    root.fg = p.foreground;
                    root.muted = p.muted;
                    root.accent = p.primary;
                    root.accentForeground = p.on_primary;
                } catch (error) {
                    console.warn("DEYRA palette unavailable; using fallback colors:", error);
                }
            }
        }
    }
    // Load the same local avatar file used by the lock screen.
    // The helper reads only the image path; it never handles passwords.
    Process {
        id: avatarRead
        command: ["deyra-avatar", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.profileAvatar = text.trim();
                root.profileAvatarRevision += 1;
            }
        }
    }
    Timer {
        interval: 3500
        repeat: true
        running: true
        onTriggered: {
            avatarRead.running = false;
            avatarRead.running = true;
        }
    }

    Process {
        id: regionProcess
        command: ["deyra-region", "get"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const value = text.trim();
                if (value.length > 0) {
                    root.weatherRegion = value;
                    regionField.text = value;
                    root.loadWeather();
                }
            }
        }
    }
    Process {
        id: weatherProcess
        command: ["deyra-region", "weather"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    const current = data.current_condition[0];
                    root.weatherTemperature = current.temp_C + "°";
                    root.weatherDescription = current.weatherDesc[0].value;
                    root.feelsLike = current.FeelsLikeC + "°";
                    root.windText = current.windspeedKmph + " km/h";
                    root.humidityText = current.humidity + "%";
                    root.cloudText = current.cloudcover + "%";
                    const hours = data.weather[0].hourly;
                    const nowHour = new Date().getHours();
                    const next = [];
                    for (let i = 0; i < hours.length; i++) {
                        const h = parseInt(hours[i].time, 10) / 100;
                        if (h >= nowHour && next.length < 4)
                            next.push({ time: hours[i].time, temp: hours[i].tempC, code: hours[i].weatherCode });
                    }
                    root.forecast = next;
                } catch (error) {
                    root.weatherTemperature = "—";
                    root.weatherDescription = "Weather unavailable";
                    root.forecast = [];
                }
            }
        }
    }
    Process {
        id: stats
        command: ["bash", "-lc", "printf 'CPU LOAD  '; awk '{print $1}' /proc/loadavg; printf 'MEMORY    '; free -h | awk '/Mem:/ {print $3 \" / \" $2}'; printf 'ROOT DISK '; df -h / | awk 'NR==2 {print $5 \" used\"}'; if command -v sensors >/dev/null 2>&1; then printf 'THERMAL   '; sensors 2>/dev/null | awk '/Package id 0:|Tctl:/ {print $4; exit}'; fi"]
        stdout: StdioCollector { onStreamFinished: root.systemInfo = text.trim() }
    }
    Process {
        id: network
        command: ["bash", "-lc", "nmcli -t -f TYPE,STATE,CONNECTION device status 2>/dev/null | awk -F: '$2==\"connected\" {print $3; found=1} END {if (!found) print \"Offline\"}'"]
        stdout: StdioCollector { onStreamFinished: root.networkInfo = text.trim() }
    }
    Process {
        id: bluetooth
        command: ["bash", "-lc", "bluetoothctl show 2>/dev/null | awk -F': ' '/Powered:/ {print $2; found=1} END {if (!found) print \"Unavailable\"}'"]
        stdout: StdioCollector { onStreamFinished: root.bluetoothInfo = text.trim() }
    }
    Process {
        id: media
        command: ["bash", "-lc", "playerctl metadata --format '{{artist}} — {{title}}' 2>/dev/null || echo 'No active player'"]
        stdout: StdioCollector { onStreamFinished: root.mediaInfo = text.trim() }
    }
    Process {
        id: audio
        command: ["bash", "-lc", "wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const match = text.match(/Volume:\\s*([0-9.]+)/);
                if (match) {
                    root.volumeLevel = Math.max(0, Math.min(1, Number(match[1])));
                    root.volumeText = Math.round(root.volumeLevel * 100) + "%";
                }
            }
        }
    }
    Process {
        id: brightness
        command: ["bash", "-lc", "brightnessctl -m 2>/dev/null | head -n1 | cut -d, -f5 | tr -d '%'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const value = parseInt(text.trim(), 10);
                root.brightnessAvailable = !isNaN(value);
                if (!isNaN(value))
                    root.brightnessLevel = Math.max(0, Math.min(100, value));
            }
        }
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        onActivated: root.closePanel()
    }

    component DeyraButton: Button {
        id: styledButton
        implicitHeight: 36
        hoverEnabled: true
        contentItem: Text {
            font.family: "Manrope"
            text: styledButton.text
            color: styledButton.enabled ? root.fg : root.muted
            font.pixelSize: 12
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 9
            color: styledButton.down ? Qt.alpha(root.accent, 0.28)
                : styledButton.hovered ? Qt.alpha(root.accent, 0.14) : root.surfaceHigh
            border.width: 1
            border.color: styledButton.activeFocus || styledButton.hovered
                ? root.accent : Qt.alpha(root.accent, 0.20)
            scale: styledButton.down ? 0.96 : 1
            Behavior on color { ColorAnimation { duration: 120 } }
            Behavior on border.color { ColorAnimation { duration: 120 } }
            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        }
    }

    component DeyraDialog: Dialog {
        id: styledDialog
        modal: true
        focus: true
        anchors.centerIn: parent
        padding: 20
        spacing: 14
        width: 350
        background: Rectangle {
            radius: 19
            color: root.surface
            border.width: 1
            border.color: Qt.alpha(root.accent, 0.55)
        }
        header: Text {
            font.family: "Space Grotesk"
            text: styledDialog.title
            color: root.accent
            font.pixelSize: 16
            font.bold: true
            padding: 20
            bottomPadding: 0
            wrapMode: Text.WordWrap
        }
        footer: DialogButtonBox {
            delegate: DeyraButton {}
            padding: 14
            spacing: 8
            background: Item {}
        }
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 190; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: 230; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 130 }
                NumberAnimation { property: "scale"; from: 1; to: 0.96; duration: 130 }
            }
        }
    }

    Process {
        id: performanceRead
        command: [root.performanceHelper, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const state = text.trim();
                root.performanceKnown = state === "on" || state === "off";
                root.performanceEnabled = state === "on";
            }
        }
        onExited: function(code, status) {
            if (code !== 0) {
                root.performanceKnown = false;
                root.performanceMessage = "Unavailable";
            }
        }
    }

    Process {
        id: performanceAction
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim().length && !root.performanceMessage.length)
                    root.performanceMessage = text.trim();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length) root.performanceMessage = text.trim();
            }
        }
        onExited: function(code, status) {
            if (code !== 0 && !root.performanceMessage.length) root.performanceMessage = "Could not apply mode.";
            performanceRead.running = true;
            root.refresh();
            root.reloadSystem(false);
        }
    }

    function setPerformanceMode(enable) {
        if (performanceAction.running || performanceRead.running || !performanceKnown || enable === performanceEnabled) return;
        performanceMessage = "";
        performanceAction.command = [performanceHelper, enable ? "enable" : "disable"];
        performanceAction.running = true;
    }

    Process {
        id: regionSave
        command: ["deyra-region", "set", root.pendingRegion]
        onExited: function(exitCode, exitStatus) {
            if (exitCode === 0) {
                regionProcess.running = false;
                regionProcess.running = true;
            }
        }
    }

    Popup {
        id: powerPopup
        x: panel.x + panel.width - width - 22
        y: panel.y + 52
        width: 220
        padding: 12
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        transformOrigin: Popup.TopRight
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 }
                NumberAnimation { property: "scale"; from: 0.88; to: 1; duration: 220; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 }
                NumberAnimation { property: "scale"; from: 1; to: 0.94; duration: 120 }
            }
        }
        background: Rectangle {
            radius: 17
            color: root.surface
            border.width: 1
            border.color: Qt.alpha(root.accent, 0.55)
        }
        contentItem: ColumnLayout {
            spacing: 6
            Text {
                font.family: "Space Grotesk"
                text: "POWER"
                color: root.muted
                font.pixelSize: 9
                font.bold: true
                font.letterSpacing: 1.3
                Layout.leftMargin: 7
                Layout.bottomMargin: 3
            }
            DeyraButton {
                text: "Lock screen"
                Layout.fillWidth: true
                onClicked: {
                    powerPopup.close();
                    root.closePanel();
                    Quickshell.execDetached(["deyra-lock-screen"]);
                }
            }
            DeyraButton {
                text: "Log out"
                Layout.fillWidth: true
                onClicked: {
                    powerPopup.close();
                    root.closePanel();
                    Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/deyra-compositor", "msg", "action", "quit"]);
                }
            }
            DeyraButton {
                text: "Suspend"
                Layout.fillWidth: true
                onClicked: {
                    powerPopup.close();
                    root.closePanel();
                    Quickshell.execDetached(["sh", "-lc", "deyra-lock-screen & sleep 1; systemctl suspend"]);
                }
            }
            DeyraButton {
                text: "Restart…"
                Layout.fillWidth: true
                onClicked: {
                    powerPopup.close();
                    rebootDialog.open();
                }
            }
            DeyraButton {
                text: "Power off…"
                Layout.fillWidth: true
                onClicked: {
                    powerPopup.close();
                    poweroffDialog.open();
                }
            }
        }
    }

    DeyraDialog {
        id: rebootDialog
        title: "Restart this computer?"
        modal: true
        anchors.centerIn: parent
        standardButtons: Dialog.Cancel | Dialog.Ok
        onAccepted: Quickshell.execDetached(["systemctl", "reboot"])
        contentItem: Text { font.family: "Manrope"; text: "Your open applications will be closed."; color: root.fg; wrapMode: Text.WordWrap }
    }

    DeyraDialog {
        id: poweroffDialog
        title: "Power off this computer?"
        modal: true
        anchors.centerIn: parent
        standardButtons: Dialog.Cancel | Dialog.Ok
        onAccepted: Quickshell.execDetached(["systemctl", "poweroff"])
        contentItem: Text { font.family: "Manrope"; text: "Your open applications will be closed."; color: root.fg; wrapMode: Text.WordWrap }
    }

    DeyraDialog {
        id: regionDialog
        title: "Weather location"
        modal: true
        anchors.centerIn: parent
        standardButtons: Dialog.Save | Dialog.Cancel
        onOpened: {
            regionField.text = "";
            regionField.forceActiveFocus();
        }
        onAccepted: {
            const city = regionField.text.trim();
            if (city.length > 0) {
                if (!regionSave.running) {
                    root.pendingRegion = city;
                    regionSave.running = true;
                }
            }
        }
        contentItem: ColumnLayout {
            implicitWidth: 310
            Text {
                font.family: "Manrope"
                text: "Detected from your system time zone by default. Enter any city to change the forecast."
                color: root.muted
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
            TextField {
                font.family: "Manrope"
                id: regionField
                placeholderText: "City, e.g. Copenhagen"
                Layout.fillWidth: true
                Layout.preferredHeight: 42
                color: root.fg
                placeholderTextColor: root.muted
                selectionColor: root.accent
                selectedTextColor: root.accentForeground
                selectByMouse: true
                leftPadding: 12
                onAccepted: regionDialog.accept()
                background: Rectangle {
                    radius: 10
                    color: root.bg
                    border.width: 1
                    border.color: regionField.activeFocus ? root.accent : Qt.alpha(root.accent, 0.25)
                    Behavior on border.color { ColorAnimation { duration: 150 } }
                }
            }
        }
    }

    property string keyboardLayouts: ""
    property string keyboardStatus: ""
    property bool keyboardReady: false
    property string keyboardPending: ""
    readonly property bool keyboardSupported: !!Quickshell.env("NIRI_SOCKET")

    Process {
        id: keyboardRead
        command: [root.systemHelper, "keyboard"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const state = JSON.parse(text);
                    root.keyboardLayouts = state.layouts;
                    keyboardField.text = state.layouts;
                    root.keyboardReady = true;
                    root.keyboardStatus = "Choose up to four layouts. Alt+Shift is enabled if no switch shortcut is set.";
                } catch (e) {
                    root.keyboardReady = false;
                    root.keyboardStatus = "Could not read keyboard settings.";
                }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim().length) root.keyboardStatus = text.trim() }
        onExited: function(code, status) {
            if (code !== 0) root.keyboardReady = false;
        }
    }

    Process {
        id: keyboardSave
        command: [root.systemHelper, "keyboard-apply", root.keyboardPending]
        stderr: StdioCollector { onStreamFinished: if (text.trim().length) root.keyboardStatus = text.trim() }
        onExited: function(code, status) {
            if (code === 0) {
                root.keyboardLayouts = root.keyboardPending;
                root.keyboardStatus = "Saved. Niri reloads the keyboard configuration automatically.";
            } else if (root.keyboardStatus === "Applying…") {
                root.keyboardStatus = "Could not save keyboard layouts.";
            }
        }
    }

    DeyraDialog {
        id: keyboardDialog
        title: "Keyboard layouts"
        modal: true
        anchors.centerIn: parent
        standardButtons: Dialog.Close
        onOpened: {
            root.keyboardReady = false;
            root.keyboardStatus = "Reading keyboard settings…";
            if (!keyboardRead.running && !keyboardSave.running) keyboardRead.running = true;
        }
        contentItem: ColumnLayout {
            implicitWidth: 350
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: "Typing languages · select to add or remove"
                color: root.fg
                font.family: "Manrope"
                wrapMode: Text.Wrap
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                Repeater {
                    model: [{code:"us", label:"English (US)"}, {code:"ru", label:"Русский"},
                            {code:"ua", label:"Українська"}, {code:"dk", label:"Dansk"},
                            {code:"gb", label:"English (UK)"}, {code:"de", label:"Deutsch"},
                            {code:"pl", label:"Polski"}, {code:"fr", label:"Français"},
                            {code:"es", label:"Español"}, {code:"se", label:"Svenska"}]
                    delegate: DeyraButton {
                        id: languageButton
                        required property var modelData
                        Layout.fillWidth: true
                        readonly property bool chosen: keyboardField.text.split(",").map(s => s.trim()).includes(modelData.code)
                        text: (chosen ? "✓  " : "+  ") + modelData.label
                        enabled: root.keyboardReady && !keyboardRead.running && !keyboardSave.running
                        onClicked: {
                            let codes = keyboardField.text.split(",").map(s => s.trim()).filter(s => s.length);
                            if (chosen) codes = codes.filter(s => s !== modelData.code);
                            else if (codes.length < 4) codes.push(modelData.code);
                            else { root.keyboardStatus = "Maximum four layouts."; return; }
                            keyboardField.text = codes.join(",");
                        }
                    }
                }
            }
            TextField {
                id: keyboardField
                Layout.fillWidth: true
                enabled: root.keyboardReady && !keyboardSave.running
                placeholderText: "us,ru,ua,dk"
                color: root.fg
                placeholderTextColor: root.muted
                font.family: "JetBrains Mono"
                selectByMouse: true
                background: Rectangle { radius: 8; color: root.bg; border.color: Qt.alpha(root.accent, 0.4) }
            }
            DeyraButton {
                Layout.fillWidth: true
                text: keyboardSave.running ? "Applying…" : "Apply keyboard layouts"
                enabled: root.keyboardReady && !keyboardRead.running && !keyboardSave.running && keyboardField.text.trim().length > 0
                onClicked: {
                    root.keyboardPending = keyboardField.text.split(",").map(s => s.trim()).join(",");
                    root.keyboardStatus = "Applying…";
                    keyboardSave.running = true;
                }
            }
            Text {
                Layout.fillWidth: true
                text: root.keyboardStatus
                textFormat: Text.PlainText
                color: root.muted
                font.family: "Manrope"
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
        }
    }

    Process {
        id: barRead
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-bar-settings", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const items = JSON.parse(text);
                    const selection = {};
                    for (const item of items) selection[item.key] = item.enabled;
                    root.barSelection = selection;
                    root.barModules = items;
                } catch (error) { root.barStatus = "Could not read bar configuration."; }
            }
        }
        onExited: function(code, status) {
            if (code !== 0) root.barStatus = "Could not read bar configuration.";
        }
    }

    Process {
        id: barSave
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-bar-settings", "apply", JSON.stringify(root.barSelection)]
        onExited: function(code, status) {
            if (code === 0) { root.barStatus = "Bar settings saved."; }
            else root.barStatus = "Could not save bar configuration.";
        }
    }

    Timer {
        interval: 12000
        running: root.activeTab === 1
        repeat: true
        onTriggered: root.reloadSystem(false)
    }

    Timer {
        interval: root.riceUpdateBusy ? 1800 : 5000
        running: root.activeTab === 1 && !riceUpdateProcess.running
        repeat: true
        onTriggered: root.readRiceUpdate("status")
    }

    Timer {
        interval: 3000
        repeat: true
        running: root.activeTab === 1
        onTriggered: root.readPackageUpdate()
    }

    Process {
        id: packageUpdateProcess
        command: [root.systemUpdater, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    if (Date.now() - root.packageUpdateStarted < 2500 && result.state !== "busy") return;
                    root.packageUpdateState = result.state;
                    root.packageUpdateMessage = result.message;
                    root.packageUpdateProgress = result.progress;
                    root.packageUpdateList = result.packages || [];
                    root.packageUpdateLog = result.log || "";
                } catch (error) {
                    root.packageUpdateState = "unsupported";
                    root.packageUpdateMessage = "System updater unavailable. Run the installer.";
                }
            }
        }
        onExited: function(code, status) {
            if (code !== 0) {
                root.packageUpdateState = "unsupported";
                root.packageUpdateMessage = "Could not read system updater status.";
            }
        }
    }

    Process {
        id: riceUpdateProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    // A detached update may not have published its first state yet.
                    if (root.riceUpdateState === "updating" && Date.now() - root.riceUpdateStarted < 2500 && result.state === "available") return;
                    root.riceUpdateState = result.state;
                    root.riceUpdateMessage = result.message;
                } catch (error) {
                    root.riceUpdateState = "error";
                    root.riceUpdateMessage = "Updater unavailable. Run the installer.";
                }
            }
        }
        onExited: function(code, status) {
            if (code !== 0 && root.riceUpdateBusy) {
                root.riceUpdateState = "error";
                root.riceUpdateMessage = "Updater failed. Check again.";
            }
        }
    }

    Process {
        id: systemStatus
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-system-status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.systemState = JSON.parse(text); }
                catch (error) { root.controlStatus = "Could not read system state."; }
            }
        }
        onExited: function(code, status) {
            if (code !== 0) {
                root.controlStatus = "System helper unavailable.";
                return;
            }
            if (root.activeTab === 1) {
                const rescan = root.requestRescan;
                root.requestRescan = false;
                root.scanWifi(rescan);
            }
        }
    }

    Process {
        id: systemAction
        command: root.systemCommand
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length) root.controlStatus = text.trim();
            }
        }
        onExited: function(code, status) {
            if (code === 0) root.controlStatus = "Settings updated.";
            else if (root.controlStatus === "Applying settings…")
                root.controlStatus = "Could not change setting.";
            root.reloadSystem(true);
            root.refresh();
        }
    }

    Process {
        id: wifiScan
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    root.wifiNetworks = result;
                    const connected = result.find(n => n.connected);
                    root.wifiStatus = connected ? "Connected · " + connected.ssid :
                        result.length ? "Not connected · " + result.length + " networks" : "No networks found.";
                } catch (error) {
                    root.wifiNetworks = [];
                    root.wifiStatus = "Could not read networks.";
                }
            }
        }
        onExited: function(code, status) {
            if (code !== 0) {
                root.wifiNetworks = [];
                root.wifiStatus = "Scan failed. Check NetworkManager and Wi-Fi.";
            }
        }
    }

    Process {
        id: wifiConnect
        command: root.wifiConnectCommand
        onExited: function(code, status) {
            root.wifiConnectCommand = [];
            wifiPassword.text = "";
            root.controlStatus = code === 0 ? "Wi-Fi connected." : "Connection failed. Check the password or saved profile.";
            root.reloadSystem(true);
            root.refresh();
        }
    }

    DeyraDialog {
        id: systemUpdateConfirm
        title: "Install system updates?"
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: ColumnLayout {
            Text {
                Layout.fillWidth: true
                font.family: "Manrope"
                text: "Review these updates. Additional dependencies may be installed. Keep the computer powered on until completion."
                wrapMode: Text.Wrap
                color: root.fg
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: 160
                clip: true
                TextArea {
                    readOnly: true
                    color: root.fg
                    font.family: "JetBrains Mono"
                    font.pixelSize: 10
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.WrapAnywhere
                    text: root.packageUpdateList.map(p => p.split(";").slice(0, 3).join("  ")).join("\n")
                }
            }
        }
        onAccepted: root.launchPackageUpdate("upgrade")
    }

    DeyraDialog {
        id: systemUpdateDetails
        title: "System update details"
        standardButtons: Dialog.Close
        contentItem: ScrollView {
            implicitHeight: 250
            clip: true
            TextArea {
                readOnly: true
                color: root.fg
                font.family: "JetBrains Mono"
                font.pixelSize: 10
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.WrapAnywhere
                text: root.packageUpdateMessage + "\n\n" + root.packageUpdateList.map(p => p.split(";").slice(0, 3).join("  ")).join("\n") + "\n\n" + root.packageUpdateLog
            }
        }
    }

    DeyraDialog {
        id: riceUpdateConfirm
        title: "Update Deyra Shell?"
        modal: true
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: Text {
            font.family: "Manrope"
            text: "The installer will back up existing configs and replace shipped DEYRA files. Local custom edits may need to be restored from backup. No system packages will be installed."
            color: root.fg
            wrapMode: Text.WordWrap
            width: 290
        }
        onAccepted: root.startRiceUpdate()
    }

    DeyraDialog {
        id: wifiPasswordDialog
        title: "Connect to Wi-Fi"
        standardButtons: Dialog.Cancel | Dialog.Ok
        onAccepted: {
            root.connectWifi(wifiPassword.text);
            wifiPassword.text = "";
        }
        onRejected: wifiPassword.text = ""
        contentItem: ColumnLayout {
            spacing: 10
            Text {
                font.family: "Manrope"
                Layout.fillWidth: true
                text: root.wifiTarget ? root.wifiTarget.ssid : ""
                textFormat: Text.PlainText
                color: root.fg
                wrapMode: Text.Wrap
            }
            Text {
                font.family: "Manrope"
                Layout.fillWidth: true
                text: "Enter the network password, or leave empty to try a saved connection."
                color: root.muted
                wrapMode: Text.WordWrap
                font.pixelSize: 11
            }
            TextField {
                font.family: "Manrope"
                id: wifiPassword
                Layout.fillWidth: true
                echoMode: TextInput.Password
                color: root.fg
                placeholderText: "Password"
                placeholderTextColor: root.muted
                onAccepted: wifiPasswordDialog.accept()
                background: Rectangle {
                    radius: 8
                    color: root.bg
                    border.color: wifiPassword.activeFocus ? root.accent : root.surfaceHigh
                }
            }
        }
    }

    Process {
        id: wallRead
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-wallpapers", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.wallpaperItems = JSON.parse(text); }
                catch (error) { root.wallpaperStatus = "Could not read wallpaper library."; }
            }
        }
        onExited: function(code, status) {
            if (code !== 0) root.wallpaperStatus = "Could not read wallpaper library.";
        }
    }

    Process {
        id: wallAction
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-wallpapers", root.wallpaperOperation, root.wallpaperPath]
        stdout: StdioCollector {
            onStreamFinished: { if (text.trim().length) root.wallpaperStatus = text.trim(); }
        }
        stderr: StdioCollector {
            onStreamFinished: { if (text.trim().length) root.wallpaperStatus = text.trim(); }
        }
        onExited: function(code, status) {
            if (code !== 0 && root.wallpaperStatus === "Working…")
                root.wallpaperStatus = "Wallpaper action failed.";
            if (!wallRead.running) wallRead.running = true;
            if (code === 0 && root.wallpaperOperation !== "add" && !paletteProcess.running)
                paletteProcess.running = true;
        }
    }

    Process {
        id: wallBrowse
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-wallpapers", "browse", root.browsePath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    root.browsePath = result.folder;
                    folderField.text = result.folder;
                    root.browseParent = result.parent;
                    root.browseItems = result.items;
                    root.browseStatus = result.items.length ? "" : "No visible folders or images.";
                } catch (error) { root.browseStatus = "Could not open folder."; }
            }
        }
        onExited: function(code, status) {
            if (code !== 0) root.browseStatus = "Could not open folder. Check the path.";
        }
    }

    DeyraDialog {
        id: wallpaperRemoveDialog
        property string targetPath: ""
        title: "Remove wallpaper?"
        standardButtons: Dialog.Cancel | Dialog.Ok
        onAccepted: root.wallpaperAction("remove", targetPath)
        contentItem: Text {
            font.family: "Manrope"
            text: "Remove this wallpaper from the local library? A backup will be kept. If it is active, another wallpaper will be applied first."
            color: root.fg
            wrapMode: Text.WordWrap
        }
    }

    Process {
        id: wallPreview
        command: [Quickshell.env("HOME") + "/.local/bin/deyra-wallpapers", "preview", root.previewPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.previewPalette = JSON.parse(text);
                    root.previewStatus = "Recommended dark palette · Matugen";
                } catch (error) {
                    root.previewStatus = "Palette unavailable. You can still add the image.";
                }
            }
        }
        onExited: function(code, status) {
            if (code !== 0) root.previewStatus = "Palette unavailable. Check Matugen installation.";
        }
    }

    DeyraDialog {
        id: wallpaperPreviewDialog
        title: root.previewImport ? "Add wallpaper" : "Wallpaper palette"
        width: Math.min(440, panel.width - 30)
        contentItem: ColumnLayout {
            spacing: 8
            Image {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(75, Math.min(150, panel.height * 0.25))
                source: wallpaperPreviewDialog.visible ? root.previewUrl : ""
                sourceSize.width: 480
                sourceSize.height: 270
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
            }
            Text {
                font.family: "Manrope"
                Layout.fillWidth: true
                text: root.previewStatus
                color: root.muted
                wrapMode: Text.WordWrap
                font.pixelSize: 11
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !!root.previewPalette.primary
                spacing: 5
                Repeater {
                    model: ["primary", "secondary", "tertiary", "background", "foreground"]
                    delegate: ColumnLayout {
                        required property string modelData
                        Layout.fillWidth: true
                        spacing: 3
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            radius: 6
                            color: root.previewPalette[modelData] || root.surface
                            border.color: Qt.alpha(root.muted, 0.4)
                        }
                        Text {
                            font.family: "Manrope"
                            Layout.fillWidth: true
                            text: modelData === "background" ? "BG" : modelData === "foreground" ? "Text" : modelData
                            font.pixelSize: 9
                            color: root.muted
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                        }
                    }
                }
            }
            Rectangle {
                visible: !!root.previewPalette.primary
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                radius: 8
                color: root.previewPalette.background || root.bg
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 5
                    Text {
                        font.family: "Manrope"
                        Layout.fillWidth: true
                        text: "Theme preview"
                        color: root.previewPalette.foreground || root.fg
                        font.pixelSize: 11
                    }
                    Rectangle {
                        Layout.preferredWidth: 75
                        Layout.fillHeight: true
                        radius: 5
                        color: root.previewPalette.primary || root.accent
                        Text {
                            font.family: "Manrope"
                            anchors.centerIn: parent
                            text: "Accent"
                            color: root.previewPalette.on_primary || root.accentForeground
                            font.pixelSize: 10
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                DeyraButton {
                    text: "Cancel"
                    Layout.fillWidth: true
                    onClicked: wallpaperPreviewDialog.close()
                }
                DeyraButton {
                    text: root.previewImport ? "Add wallpaper" : "Apply wallpaper"
                    Layout.fillWidth: true
                    enabled: !wallAction.running && !wallRead.running
                    onClicked: {
                        root.wallpaperAction(root.previewImport ? "add" : "apply", root.previewPath);
                        wallpaperPreviewDialog.close();
                    }
                }
            }
        }
    }

    DeyraDialog {
        id: wallpaperBrowser
        title: "Add wallpaper"
        width: Math.min(560, panel.width - 30)
        onOpened: root.browseFolder(root.browsePath)
        contentItem: ColumnLayout {
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                DeyraButton {
                    text: "Up"
                    enabled: !wallBrowse.running
                    onClicked: root.browseFolder(root.browseParent)
                }
                TextField {
                    font.family: "Manrope"
                    id: folderField
                    Layout.fillWidth: true
                    text: root.browsePath
                    color: root.fg
                    selectByMouse: true
                    onAccepted: root.browseFolder(text)
                    background: Rectangle { radius: 8; color: root.bg; border.color: root.accent }
                }
                DeyraButton {
                    text: "Go"
                    enabled: !wallBrowse.running
                    onClicked: root.browseFolder(folderField.text)
                }
            }
            Text { font.family: "Manrope"; text: root.browseStatus; color: root.muted; Layout.fillWidth: true; wrapMode: Text.WordWrap }
            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(270, panel.height * 0.45)
                clip: true
                spacing: 4
                model: root.browseItems
                ScrollBar.vertical: ScrollBar {}
                delegate: DeyraButton {
                    required property var modelData
                    width: ListView.view.width - 12
                    text: (modelData.directory ? "Folder  ·  " : "Image  ·  ") + modelData.name
                    enabled: !wallBrowse.running && !wallAction.running && !wallRead.running
                    onClicked: {
                        if (modelData.directory) root.browseFolder(modelData.path);
                        else {
                            wallpaperBrowser.close();
                            root.showWallpaperPreview(modelData.path, modelData.url, true);
                        }
                    }
                }
            }
            DeyraButton { text: "Cancel"; Layout.fillWidth: true; onClicked: wallpaperBrowser.close() }
        }
    }


    Rectangle {
        anchors.fill: parent
        color: "#33000000"
        MouseArea { anchors.fill: parent; onClicked: root.closePanel() }
    }

    Rectangle {
        id: panel
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(58, parent.height * 0.075) + root.panelOffset
        width: Math.min(parent.width * 0.92, 1040)
        height: Math.min(parent.height * 0.84, parent.height - Math.max(58, parent.height * 0.075) - 20)
        opacity: 0
        radius: 22
        color: root.bg
        border.width: 1
        border.color: Qt.alpha(root.accent, 0.55)
        clip: true
        MouseArea { anchors.fill: parent; onClicked: function(mouse) { mouse.accepted = false } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                DeyraButton {
                    text: "⚙"
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 36
                    onClicked: root.switchTab(3)
                    ToolTip.visible: hovered
                    ToolTip.text: "Bar settings"
                }
                Text { font.family: "Manrope"; text: root.mediaInfo; color: root.fg; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: 250 }
                Item { Layout.fillWidth: true }
                Text { font.family: "JetBrains Mono"; text: root.clockText; color: root.fg; font.pixelSize: 14; font.bold: true }
                Text { font.family: "Manrope"; text: root.shortDate; color: root.muted; font.pixelSize: 11 }
                Rectangle {
                    radius: 10
                    color: root.surface
                    Layout.preferredHeight: 34
                    Layout.preferredWidth: 220
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 5
                        Text { font.family: "Manrope"; text: "◉  " + root.networkInfo; color: root.fg; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                        Text { font.family: "Manrope"; text: "BT " + root.bluetoothInfo; color: root.muted; font.pixelSize: 10 }
                    }
                }
                Rectangle {
                    radius: 10
                    color: root.surface
                    Layout.preferredHeight: 34
                    Layout.preferredWidth: 92
                    Text { font.family: "Manrope"; anchors.centerIn: parent; text: "◖ " + root.volumeText; color: root.fg; font.pixelSize: 11 }
                }
                DeyraButton {
                    text: "⏻"
                    onClicked: powerPopup.open()
                }
                Button {
                    text: "×"
                    onClicked: root.closePanel()
                    background: Rectangle { radius: 9; color: root.surfaceHigh }
                    contentItem: Text { font.family: "Manrope"; text: parent.text; color: root.fg; font.pixelSize: 20; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: ["Overview", "System", "Wallpapers", "Bar"]
                    delegate: DeyraButton {
                        id: tabButton
                        required property int index
                        required property string modelData
                        Layout.fillWidth: true
                        text: modelData
                        onClicked: root.switchTab(index)
                        background: Rectangle {
                            radius: 10
                            color: root.activeTab === tabButton.index ? root.accent
                                : tabButton.hovered ? Qt.alpha(root.accent, 0.18) : root.surface
                            border.color: root.activeTab === tabButton.index ? root.accent : Qt.alpha(root.accent, 0.18)
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                        contentItem: Text {
                            font.family: "Manrope"
                            text: tabButton.text
                            color: root.activeTab === tabButton.index ? root.accentForeground : root.fg
                            font.pixelSize: 12
                            font.bold: root.activeTab === tabButton.index
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }

            RowLayout {
                visible: root.activeTab === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 18

                Rectangle {
                    Layout.preferredWidth: panel.width * 0.245
                    Layout.fillHeight: true
                    radius: 16
                    color: Qt.alpha(root.surface, 0.76)
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 12
                        RowLayout {
                            Layout.fillWidth: true
                            Text { font.family: "Space Grotesk"; text: Qt.formatDate(root.monthCursor, "MMMM yyyy").toUpperCase(); color: root.fg; font.pixelSize: 15; font.bold: true }
                            Item { Layout.fillWidth: true }
                            Button { text: "‹"; onClicked: root.shiftMonth(-1); palette.buttonText: root.fg; background: Rectangle { color: root.surfaceHigh; radius: 7 } }
                            Button { text: "›"; onClicked: root.shiftMonth(1); palette.buttonText: root.fg; background: Rectangle { color: root.surfaceHigh; radius: 7 } }
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 7
                            rowSpacing: 10
                            columnSpacing: 3
                            Repeater {
                                model: ["MO","TU","WE","TH","FR","SA","SU"]
                                delegate: Text {
                                    font.family: "Manrope"
                                    required property string modelData
                                    Layout.fillWidth: true
                                    text: modelData
                                    color: root.fg
                                    font.pixelSize: 9
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                            Repeater {
                                model: root.calendarCells
                                delegate: Rectangle {
                                    id: calendarDay
                                    required property int modelData
                                    readonly property bool isToday: modelData > 0 && modelData === root.selectedDay
                                        && root.monthCursor.getMonth() === new Date().getMonth()
                                        && root.monthCursor.getFullYear() === new Date().getFullYear()
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 34
                                    radius: 8
                                    color: isToday ? root.accent : "transparent"
                                    Text {
                                        font.family: "Manrope"
                                        anchors.centerIn: parent
                                        text: calendarDay.modelData > 0 ? calendarDay.modelData : ""
                                        color: calendarDay.isToday ? root.accentForeground : root.fg
                                        font.pixelSize: 12
                                        font.bold: calendarDay.isToday
                                    }
                                }
                            }
                        }
                        Item { Layout.fillHeight: true }
                        Text { font.family: "Space Grotesk"; text: "LOCAL CALENDAR"; color: root.muted; font.pixelSize: 9; font.letterSpacing: 1.2 }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 10
                        Item { Layout.fillHeight: true }
                        Text {
                            font.family: "JetBrains Mono"
                            Layout.fillWidth: true
                            text: root.clockText
                            color: root.fg
                            font.pixelSize: Math.min(100, panel.height * 0.19)
                            font.weight: Font.Light
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Text {
                            font.family: "Manrope"
                            Layout.fillWidth: true
                            text: root.dateText
                            color: root.muted
                            font.pixelSize: 15
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Item { Layout.fillHeight: true }
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 8
                            Button {
                                text: "‹"
                                onClicked: Quickshell.execDetached(["playerctl", "previous"])
                                background: Rectangle {
                                    color: root.surface
                                    radius: 8
                                }
                                contentItem: Text {
                                    text: "‹"
                                    color: root.fg
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                            Button {
                                text: "Ⅱ"
                                onClicked: Quickshell.execDetached(["playerctl", "play-pause"])
                                background: Rectangle {
                                    color: root.accent
                                    radius: 8
                                }
                                contentItem: Text {
                                    text: "Ⅱ"
                                    color: root.accentForeground
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                            Button {
                                text: "›"
                                onClicked: Quickshell.execDetached(["playerctl", "next"])
                                background: Rectangle {
                                    color: root.surface
                                    radius: 8
                                }
                                contentItem: Text {
                                    text: "›"
                                    color: root.fg
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }
                        Text { font.family: "Manrope"; Layout.fillWidth: true; text: root.mediaInfo; color: root.muted; font.pixelSize: 11; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight }
                        Item { Layout.fillHeight: true }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: panel.width * 0.255
                    Layout.fillHeight: true
                    radius: 16
                    color: Qt.alpha(root.surface, 0.76)
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 12
                        RowLayout {
                            Layout.fillWidth: true
                            Text { font.family: "Manrope"; text: root.weatherRegion.toUpperCase(); color: root.muted; font.pixelSize: 10; font.bold: true; elide: Text.ElideRight; Layout.fillWidth: true }
                            DeyraButton {
                                text: "···"
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 28
                                onClicked: regionDialog.open()
                            }
                        }
                        Item { Layout.fillHeight: true }
                        Text { font.family: "JetBrains Mono"; text: root.weatherTemperature; color: root.fg; font.pixelSize: 76; font.weight: Font.Light }
                        Text { font.family: "Manrope"; text: root.weatherDescription; color: root.fg; font.pixelSize: 17 }
                        Text { font.family: "Manrope"; text: "Feels like " + root.feelsLike; color: root.muted; font.pixelSize: 11 }
                        Item { Layout.fillHeight: true }
                        Text { font.family: "Space Grotesk"; text: "HOURLY FORECAST"; color: root.muted; font.pixelSize: 9; font.bold: true; font.letterSpacing: 1 }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: root.forecast
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 86
                                    radius: 10
                                    color: root.surfaceHigh
                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        Text { font.family: "JetBrains Mono"; text: String(modelData.time).padStart(4, "0").slice(0,2) + ":00"; color: root.muted; font.pixelSize: 9; Layout.alignment: Qt.AlignHCenter }
                                        Text { text: "☁"; color: root.fg; font.pixelSize: 18; Layout.alignment: Qt.AlignHCenter }
                                        Text { font.family: "JetBrains Mono"; text: modelData.temp + "°"; color: root.fg; font.pixelSize: 12; Layout.alignment: Qt.AlignHCenter }
                                    }
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [
                                    {label:"WIND",value:root.windText},
                                    {label:"HUMIDITY",value:root.humidityText},
                                    {label:"CLOUD",value:root.cloudText}
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 55
                                    radius: 9
                                    color: root.surfaceHigh
                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        Text { font.family: "Manrope"; text: modelData.label; color: root.muted; font.pixelSize: 8; Layout.alignment: Qt.AlignHCenter }
                                        Text { font.family: "JetBrains Mono"; text: modelData.value; color: root.fg; font.pixelSize: 12; font.bold: true; Layout.alignment: Qt.AlignHCenter }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                visible: root.activeTab === 1
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    radius: 16
                    color: root.surface
                    border.width: 1
                    border.color: Qt.alpha(root.accent, 0.18)
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                font.family: "Space Grotesk"
                                text: "WI-FI"
                                color: root.accent
                                font.bold: true
                                font.pixelSize: 13
                            }
                            Item { Layout.fillWidth: true }
                            DeyraButton {
                                text: wifiScan.running ? "Scanning…" : "Scan"
                                enabled: !root.systemBusy && !wifiScan.running && !systemStatus.running
                                         && root.systemState.radios.wifi === true && !root.systemState.airplane
                                onClicked: root.scanWifi(true)
                            }
                        }
                        Text {
                            font.family: "Manrope"
                            Layout.fillWidth: true
                            text: root.wifiStatus
                            textFormat: Text.PlainText
                            color: root.muted
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        ListView {
                            id: systemWifiList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 5
                            model: root.activeTab === 1 ? root.wifiNetworks : []
                            ScrollBar.vertical: ScrollBar {}
                            delegate: DeyraButton {
                                id: networkButton
                                required property var modelData
                                width: Math.max(0, systemWifiList.width - 12)
                                implicitHeight: 48
                                enabled: !root.systemBusy && !wifiScan.running && !systemStatus.running
                                         && !root.systemState.airplane && !modelData.connected
                                onClicked: root.selectWifi(modelData)
                                contentItem: RowLayout {
                                    spacing: 8
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            font.family: "Manrope"
                                            Layout.fillWidth: true
                                            text: networkButton.modelData.ssid
                                            textFormat: Text.PlainText
                                            color: root.fg
                                            font.bold: networkButton.modelData.connected
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            font.family: "Manrope"
                                            Layout.fillWidth: true
                                            text: networkButton.modelData.connected ? "Connected" :
                                                networkButton.modelData.secured ? networkButton.modelData.security : "Open network"
                                            textFormat: Text.PlainText
                                            color: networkButton.modelData.connected ? root.accent : root.muted
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Text {
                                        font.family: "Manrope"
                                        text: networkButton.modelData.signal + "%"
                                        color: root.accent
                                        font.pixelSize: 11
                                    }
                                }
                            }
                        }
                        DeyraButton {
                            text: "Network settings…"
                            Layout.fillWidth: true
                            enabled: !root.systemBusy
                            onClicked: {
                                root.closePanel();
                                Quickshell.execDetached(["deyra-wifi"]);
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    radius: 16
                    color: root.surface
                    border.width: 1
                    border.color: Qt.alpha(root.accent, 0.18)
                    Flickable {
                        id: systemControlsScroll
                        anchors.fill: parent
                        anchors.margins: 12
                        contentWidth: width
                        contentHeight: systemControls.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar {}
                        ColumnLayout {
                            id: systemControls
                            width: Math.max(0, systemControlsScroll.width - 8)
                            spacing: 8
                            Text { font.family: "Space Grotesk"; text: "QUICK CONTROLS"; color: root.accent; font.bold: true; font.pixelSize: 13 }
                            DeyraButton {
                                Layout.fillWidth: true
                                implicitHeight: 36
                                text: root.keyboardSupported ? "Keyboard layouts" + (root.keyboardLayouts.length ? " · " + root.keyboardLayouts : "") : "Keyboard layouts · Niri only"
                                enabled: root.keyboardSupported && !keyboardRead.running && !keyboardSave.running
                                onClicked: keyboardDialog.open()
                            }
                            DeyraButton {
                                Layout.fillWidth: true
                                implicitHeight: 36
                                text: "GitHub Style Importer · Beta"
                                onClicked: {
                                    root.closePanel();
                                    Quickshell.execDetached(["quickshell", "--no-duplicate", "--config", "deyra-style-importer"]);
                                }
                            }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 6
                                rowSpacing: 6
                                Repeater {
                                    model: [
                                        {key: "wifi", label: "Wi-Fi"},
                                        {key: "bluetooth", label: "Bluetooth"},
                                        {key: "airplane", label: "Airplane"},
                                        {key: "devices", label: "Bluetooth devices"}
                                    ]
                                    delegate: DeyraButton {
                                        id: radioButton
                                        required property var modelData
                                        readonly property bool active: modelData.key === "airplane" ? root.systemState.airplaneComplete :
                                            modelData.key === "devices" ? false : root.systemState.radios[modelData.key] === true
                                        readonly property bool available: modelData.key === "airplane" ?
                                            (root.systemState.airplane || Object.values(root.systemState.radios).some(v => v !== null)) :
                                            modelData.key === "devices" ? true :
                                            root.systemState.radios[modelData.key] !== null && !root.systemState.airplane
                                        Layout.fillWidth: true
                                        implicitHeight: 44
                                        text: modelData.label + (modelData.key === "devices" ? "…" :
                                            modelData.key === "airplane" && root.systemState.airplane && !root.systemState.airplaneComplete ? " · Partial" :
                                            !available ? " · N/A" : active ? " · On" : " · Off")
                                        enabled: available && !root.systemBusy && !systemStatus.running && !wifiScan.running
                                        background: Rectangle {
                                            radius: 10
                                            color: radioButton.active ? Qt.alpha(root.accent, 0.26) :
                                                radioButton.hovered ? Qt.alpha(root.accent, 0.12) : root.surfaceHigh
                                            border.width: 1
                                            border.color: radioButton.active ? root.accent : Qt.alpha(root.accent, 0.16)
                                            Behavior on color { ColorAnimation { duration: 150 } }
                                        }
                                        onClicked: {
                                            if (modelData.key === "devices") {
                                                root.closePanel();
                                                Quickshell.execDetached(["blueman-manager"]);
                                            } else if (modelData.key === "airplane") {
                                                root.changeSystem(["airplane", root.systemState.airplane ? "off" : "on"]);
                                            } else {
                                                root.changeSystem(["radio", modelData.key, active ? "off" : "on"]);
                                            }
                                        }
                                    }
                                }
                            }
                            Text {
                                font.family: "Manrope"
                                Layout.fillWidth: true
                                text: "Airplane disables managed Wi-Fi, Bluetooth and mobile broadband; wired connections stay on."
                                color: root.muted
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }
                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Qt.alpha(root.accent, 0.2) }
                            Text { font.family: "Space Grotesk"; text: "POWER & BATTERY"; color: root.accent; font.bold: true; font.pixelSize: 12 }
                            Text {
                                font.family: "Manrope"
                                Layout.fillWidth: true
                                text: root.systemState.battery.length ? root.systemState.battery.map(b => b.percent + "% · " + b.status).join("  /  ") : "No battery detected · AC power"
                                color: root.fg
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                            Repeater {
                                model: [
                                    {key: "power-saver", label: "Power saver"},
                                    {key: "balanced", label: "Balanced"},
                                    {key: "performance", label: "Performance"}
                                ]
                                delegate: DeyraButton {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 32
                                    text: (root.systemState.profile === modelData.key ? "✓  " : "") + modelData.label +
                                        (root.systemState.profiles.indexOf(modelData.key) < 0 ? " · Unavailable" : "")
                                    enabled: root.systemState.profiles.indexOf(modelData.key) >= 0
                                             && root.systemState.profile !== modelData.key && !root.systemBusy
                                             && !systemStatus.running && !wifiScan.running
                                    onClicked: root.changeSystem(["profile", modelData.key])
                                }
                            }
                            Text {
                                font.family: "Manrope"
                                Layout.fillWidth: true
                                visible: root.systemState.profiles.length === 0
                                text: root.systemState.profileInstalled ? "Power profile service unavailable." : "Install power-profiles-daemon to enable power profiles."
                                color: root.muted
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                font.family: "Manrope"
                                Layout.fillWidth: true
                                visible: root.controlStatus.length > 0
                                text: root.controlStatus
                                textFormat: Text.PlainText
                                color: root.muted
                                font.pixelSize: 11
                                wrapMode: Text.Wrap
                            }

                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Qt.alpha(root.accent, 0.2) }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 10
                                rowSpacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    font.family: "Space Grotesk"
                                    text: "SHELL UPDATER"
                                    color: root.accent
                                    font.bold: true
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    font.family: "Space Grotesk"
                                    text: "SYSTEM UPDATER"
                                    color: root.accent
                                    font.bold: true
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.alignment: Qt.AlignTop
                                    font.family: "Manrope"
                                    text: (root.riceUpdateState === "error" ? "Error: " : "") + root.riceUpdateMessage
                                    textFormat: Text.PlainText
                                    color: ["available", "updated", "error"].indexOf(root.riceUpdateState) >= 0 ? root.accent : root.muted
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.alignment: Qt.AlignTop
                                    font.family: "Manrope"
                                    text: root.packageUpdateMessage
                                    textFormat: Text.PlainText
                                    color: ["available", "error"].indexOf(root.packageUpdateState) >= 0 ? root.accent : root.muted
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }
                                DeyraButton {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 32
                                    text: root.riceUpdateState === "checking" ? "Checking…" : "Check updates"
                                    enabled: !root.riceUpdateBusy && !riceUpdateProcess.running && root.packageUpdateState !== "busy"
                                    onClicked: root.readRiceUpdate("check")
                                }
                                DeyraButton {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 32
                                    text: "Check updates"
                                    enabled: root.packageUpdateState !== "busy" && root.packageUpdateState !== "unsupported" && !root.riceUpdateBusy
                                    onClicked: root.launchPackageUpdate("check")
                                }
                                DeyraButton {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 32
                                    text: root.riceUpdateState === "updating" ? "Updating…" : "Update rice"
                                    enabled: root.riceUpdateState === "available" && !riceUpdateProcess.running && root.packageUpdateState !== "busy"
                                    onClicked: riceUpdateConfirm.open()
                                }
                                DeyraButton {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 32
                                    text: "Update system"
                                    enabled: root.packageUpdateState === "available" && !root.riceUpdateBusy
                                    onClicked: systemUpdateConfirm.open()
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.alignment: Qt.AlignTop
                                    font.family: "Manrope"
                                    text: "Config backups · GitHub"
                                    color: root.muted
                                    font.pixelSize: 10
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.alignment: Qt.AlignTop
                                    font.family: "Manrope"
                                    text: "Native packages · Polkit"
                                    color: root.muted
                                    font.pixelSize: 10
                                    wrapMode: Text.Wrap
                                }
                                Item { Layout.fillWidth: true; Layout.preferredWidth: 1 }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    spacing: 4
                                    ProgressBar {
                                        visible: root.packageUpdateState === "busy"
                                        Layout.fillWidth: true
                                        from: 0
                                        to: 100
                                        value: Math.max(0, root.packageUpdateProgress)
                                        indeterminate: root.packageUpdateProgress < 0
                                    }
                                    Text {
                                        visible: root.packageUpdateState === "busy" && root.packageUpdateProgress >= 0
                                        font.family: "Manrope"
                                        font.pixelSize: 10
                                        color: root.accent
                                        text: root.packageUpdateProgress + "%"
                                    }
                                    DeyraButton {
                                        Layout.fillWidth: true
                                        implicitHeight: 28
                                        text: "Details"
                                        onClicked: systemUpdateDetails.open()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                visible: root.activeTab === 1
                Layout.fillWidth: true
                spacing: 10
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 72
                    radius: 13
                    color: Qt.alpha(root.surface, 0.8)
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        Text { font.family: "Space Grotesk"; text: "SYSTEM"; color: root.accent; font.pixelSize: 9; font.bold: true }
                        Text { font.family: "Manrope"; text: root.systemInfo.replace(/\n/g, "    ·    "); color: root.fg; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                    }
                }
                Rectangle {
                    Layout.preferredWidth: 205
                    Layout.preferredHeight: 72
                    radius: 14
                    color: Qt.alpha(root.surface, 0.88)
                    border.width: 1
                    border.color: Qt.alpha(root.accent, 0.16)
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 5
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "◖"; color: root.accent; font.pixelSize: 15 }
                            Text { font.family: "Space Grotesk"; text: "VOLUME"; color: root.fg; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.8 }
                            Item { Layout.fillWidth: true }
                            Text { font.family: "JetBrains Mono"; text: root.volumeText; color: root.muted; font.pixelSize: 10 }
                        }
                        Slider {
                            id: volumeSlider
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            from: 0
                            to: 1
                            value: root.volumeLevel
                            onMoved: {
                                root.volumeLevel = value;
                                Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", value.toFixed(2)]);
                            }
                            background: Rectangle {
                                x: volumeSlider.leftPadding
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.availableWidth
                                height: 5
                                radius: 3
                                color: root.surfaceHigh
                                Rectangle {
                                    width: volumeSlider.visualPosition * parent.width
                                    height: parent.height
                                    radius: 3
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: "#82d9e5" }
                                        GradientStop { position: 1; color: root.accent }
                                    }
                                }
                            }
                            handle: Rectangle {
                                x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: 13
                                height: 13
                                radius: 7
                                color: root.fg
                                border.width: 2
                                border.color: root.accent
                            }
                        }
                    }
                }
                Rectangle {
                    Layout.preferredWidth: 205
                    Layout.preferredHeight: 72
                    radius: 14
                    color: Qt.alpha(root.surface, 0.88)
                    border.width: 1
                    border.color: Qt.alpha(root.accent, 0.16)
                    opacity: root.brightnessAvailable ? 1 : 0.62
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 5
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "☼"; color: root.accent; font.pixelSize: 17 }
                            Text { font.family: "Space Grotesk"; text: "BRIGHTNESS"; color: root.fg; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.8 }
                            Item { Layout.fillWidth: true }
                            Text { font.family: "JetBrains Mono"; text: root.brightnessAvailable ? root.brightnessLevel + "%" : "N/A"; color: root.muted; font.pixelSize: 10 }
                        }
                        Slider {
                            id: brightnessSlider
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            from: 1
                            to: 100
                            value: root.brightnessLevel
                            enabled: root.brightnessAvailable
                            onMoved: {
                                root.brightnessLevel = Math.round(value);
                                Quickshell.execDetached(["brightnessctl", "set", Math.round(value) + "%"]);
                            }
                            background: Rectangle {
                                x: brightnessSlider.leftPadding
                                y: brightnessSlider.topPadding + brightnessSlider.availableHeight / 2 - height / 2
                                width: brightnessSlider.availableWidth
                                height: 5
                                radius: 3
                                color: root.surfaceHigh
                                Rectangle {
                                    width: brightnessSlider.visualPosition * parent.width
                                    height: parent.height
                                    radius: 3
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: "#f4d58d" }
                                        GradientStop { position: 1; color: root.accent }
                                    }
                                }
                            }
                            handle: Rectangle {
                                x: brightnessSlider.leftPadding + brightnessSlider.visualPosition * (brightnessSlider.availableWidth - width)
                                y: brightnessSlider.topPadding + brightnessSlider.availableHeight / 2 - height / 2
                                width: 13
                                height: 13
                                radius: 7
                                color: root.fg
                                border.width: 2
                                border.color: root.accent
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: root.activeTab === 2
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        font.family: "Manrope"
                        text: "WALLPAPER LIBRARY  ·  " + root.wallpaperItems.length
                        color: root.accent
                        font.bold: true
                        font.pixelSize: 12
                    }
                    Item { Layout.fillWidth: true }
                    DeyraButton {
                        text: "Reload"
                        enabled: !wallRead.running && !wallAction.running
                        onClicked: wallRead.running = true
                    }
                    DeyraButton {
                        text: "+ Add wallpaper"
                        enabled: !wallRead.running && !wallAction.running
                        onClicked: wallpaperBrowser.open()
                    }
                }
                GridView {
                    id: wallpaperGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    cellWidth: Math.floor(width / Math.max(1, Math.floor(width / 190)))
                    cellHeight: 169
                    model: root.activeTab === 2 ? root.wallpaperItems : []
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: wallpaperCard
                        required property var modelData
                        width: wallpaperGrid.cellWidth - 10
                        height: wallpaperGrid.cellHeight - 10
                        radius: 12
                        color: root.surface
                        border.width: 1
                        border.color: modelData.active ? root.accent : Qt.alpha(root.accent, 0.18)
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 4
                            Image {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                source: wallpaperCard.modelData.url
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    enabled: !wallPreview.running && !wallRead.running && !wallAction.running
                                    onClicked: root.showWallpaperPreview(wallpaperCard.modelData.path, wallpaperCard.modelData.url, false)
                                }
                                sourceSize.width: 320
                                sourceSize.height: 180
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                            }
                            Text {
                                font.family: "Manrope"
                                Layout.fillWidth: true
                                text: (wallpaperCard.modelData.active ? "✓ " : "") + wallpaperCard.modelData.name
                                color: root.fg
                                elide: Text.ElideRight
                                font.pixelSize: 11
                            }
                            Text {
                                font.family: "Manrope"
                                Layout.fillWidth: true
                                text: wallpaperCard.modelData.collection
                                color: root.muted
                                elide: Text.ElideRight
                                font.pixelSize: 10
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                DeyraButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 28
                                    text: wallpaperCard.modelData.active ? "Active" : "Apply"
                                    enabled: !wallpaperCard.modelData.active && !wallRead.running && !wallAction.running
                                    onClicked: root.wallpaperAction("apply", wallpaperCard.modelData.path)
                                }
                                DeyraButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 28
                                    text: "Remove"
                                    enabled: root.wallpaperItems.length > 1 && !wallRead.running && !wallAction.running
                                    onClicked: {
                                        wallpaperRemoveDialog.targetPath = wallpaperCard.modelData.path;
                                        wallpaperRemoveDialog.open();
                                    }
                                }
                            }
                        }
                    }
                }
                Text {
                    font.family: "Manrope"
                    Layout.fillWidth: true
                    text: root.wallpaperStatus.length ? root.wallpaperStatus : "Click a preview to inspect its Matugen palette. Your images appear in Win+B."
                    color: root.muted
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                }
            }

            ColumnLayout {
                visible: root.activeTab === 3
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8
                Text { font.family: "Space Grotesk"; text: "BAR MODULES"; color: root.accent; font.bold: true; font.pixelSize: 13 }
                Text { font.family: "Manrope"; text: root.barStatus; color: root.muted; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                ListView {
                    id: barList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: root.barModules
                    ScrollBar.vertical: ScrollBar {}
                    delegate: DeyraButton {
                        required property var modelData
                        width: barList.width - 12
                        text: (root.barSelection[modelData.key] ? "✓  " : "○  ") + modelData.label
                        enabled: !barSave.running && !barRead.running
                        onClicked: {
                            const next = Object.assign({}, root.barSelection);
                            next[modelData.key] = !next[modelData.key];
                            root.barSelection = next;
                        }
                    }
                }
                DeyraButton {
                    text: barSave.running ? "Saving…" : "Apply bar settings"
                    enabled: root.barModules.length > 0 && !barRead.running && !barSave.running
                    Layout.fillWidth: true
                    onClicked: barSave.running = true
                }
            }

            RowLayout {
                visible: root.activeTab === 0
                Layout.fillWidth: true
                Text { font.family: "Space Grotesk"; text: "CONTROL CENTER"; color: root.muted; font.pixelSize: 9; font.letterSpacing: 1 }
                ColumnLayout {
                    Layout.preferredWidth: 178
                    spacing: 3
                    Text {
                        font.family: "Space Grotesk"
                        text: "SWITCH MODE"
                        color: root.muted
                        font.pixelSize: 9
                        font.letterSpacing: 1
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 9
                        color: root.surfaceHigh
                        border.width: 1
                        border.color: Qt.alpha(root.accent, 0.35)
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2
                            Repeater {
                                model: ["Standard", "Gaming"]
                                delegate: Rectangle {
                                    required property string modelData
                                    required property int index
                                    readonly property bool selected: root.performanceKnown && root.performanceEnabled === (index === 1)
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.fillHeight: true
                                    radius: 7
                                    color: selected ? root.accent : modeMouse.containsMouse ? root.surface : "transparent"
                                    opacity: performanceAction.running || performanceRead.running ? 0.55 : 1
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData
                                        font.family: "Manrope"
                                        font.pixelSize: 11
                                        font.bold: selected
                                        color: selected ? root.bg : root.fg
                                    }
                                    MouseArea {
                                        id: modeMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        enabled: root.performanceKnown && !performanceAction.running && !performanceRead.running
                                        onClicked: root.setPerformanceMode(index === 1)
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        visible: performanceAction.running || root.performanceMessage.length > 0
                        Layout.fillWidth: true
                        text: performanceAction.running ? "Scanning background services…" : root.performanceMessage
                        color: root.muted
                        font.family: "Manrope"
                        font.pixelSize: 9
                        elide: Text.ElideRight
                        ToolTip.visible: modeMessageHover.hovered
                        ToolTip.text: text
                        HoverHandler { id: modeMessageHover }
                    }
                }
                Item { Layout.fillWidth: true }

                // Right-side avatar picker card. No extra dialog or QML module.
                Rectangle {
                    Layout.preferredWidth: 184
                    Layout.preferredHeight: 42
                    radius: 11
                    color: root.surfaceHigh
                    border.width: 1
                    border.color: Qt.alpha(root.accent, 0.4)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 9
                        Rectangle {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            radius: 15
                            clip: true
                            color: root.surface
                            Image {
                                anchors.fill: parent
                                source: root.profileAvatar.length
                                    ? "file://" + root.profileAvatar + "?revision=" + root.profileAvatarRevision : ""
                                visible: root.profileAvatar.length > 0
                                fillMode: Image.PreserveAspectCrop
                                cache: false
                                asynchronous: true
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "●"
                                visible: root.profileAvatar.length === 0
                                color: root.accent
                                font.pixelSize: 21
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                font.family: "Space Grotesk"
                                text: "LOCK AVATAR"
                                color: root.fg
                                font.pixelSize: 10
                                font.bold: true
                            }
                            Text {
                                font.family: "Space Grotesk"
                                text: "CHOOSE IMAGE"
                                color: root.accent
                                font.pixelSize: 9
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(["deyra-avatar", "pick"])
                    }
                }

                Text { font.family: "Space Grotesk"; text: "ESC TO CLOSE"; color: root.muted; font.pixelSize: 9 }
            }
        }
    }
}
