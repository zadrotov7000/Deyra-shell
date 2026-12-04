import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

Scope {
    id: root

    property string wallpaperPath: ""
    property string clockText: Qt.formatDateTime(new Date(), "HH:mm")
    property string dateText: Qt.formatDateTime(new Date(), "dddd, d MMMM")
    property string statusText: "ENTER YOUR PASSWORD"
    property string pendingPassword: ""
    property bool unlockVisible: false
    property bool unlocking: false
    property bool authenticating: false
    property bool failed: false

    property string profileAvatar: ""
    property string profileName: Quickshell.env("USER") || "User"
    property string weatherTemp: "—"
    property string weatherDesc: "Weather unavailable"
    property string weatherWind: "—"
    property string weatherHumidity: "—"
    property var calendarMonth: new Date(new Date().getFullYear(), new Date().getMonth(), 1)
    property var calendarDays: makeCalendar()

    function makeCalendar() {
        const first = new Date(calendarMonth.getFullYear(), calendarMonth.getMonth(), 1);
        const offset = (first.getDay() + 6) % 7;
        const count = new Date(calendarMonth.getFullYear(), calendarMonth.getMonth() + 1, 0).getDate();
        const days = [];
        for (let i = 0; i < 42; ++i) {
            const number = i - offset + 1;
            days.push(number >= 1 && number <= count ? number : 0);
        }
        return days;
    }

    function shiftMonth(step) {
        calendarMonth = new Date(calendarMonth.getFullYear(), calendarMonth.getMonth() + step, 1);
        calendarDays = makeCalendar();
    }

    function authenticate(password) {
        if (authenticating || unlocking || !password || password.length === 0)
            return;
        pendingPassword = password;
        statusText = "Verifying…";
        failed = false;
        authenticating = true;
        if (!pam.start()) {
            authenticating = false;
            pendingPassword = "";
            statusText = "Authentication could not be started";
            failed = true;
        }
    }

    Component.onCompleted: {
        wallpaperProcess.running = true;
        avatarProcess.running = true;
        weatherProcess.running = true;
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            root.clockText = Qt.formatDateTime(new Date(), "HH:mm");
            root.dateText = Qt.locale("en_US").toString(new Date(), "dddd, d MMMM");
        }
    }

    Process {
        id: wallpaperProcess
        command: ["cat", (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/deyra-shell/current-wallpaper"]
        stdout: StdioCollector {
            onStreamFinished: root.wallpaperPath = text.trim()
        }
    }


    Timer {
        interval: 900000
        repeat: true
        running: true
        onTriggered: weatherProcess.running = true
    }

    Process {
        id: avatarProcess
        command: ["deyra-avatar", "get"]
        stdout: StdioCollector {
            onStreamFinished: root.profileAvatar = text.trim()
        }
    }

    Process {
        id: weatherProcess
        command: ["deyra-region", "weather"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    const now = result.current_condition[0];
                    root.weatherTemp = now.temp_C + "°";
                    root.weatherDesc = now.weatherDesc[0].value;
                    root.weatherWind = now.windspeedKmph + " km/h";
                    root.weatherHumidity = now.humidity + "%";
                } catch (error) {
                    root.weatherTemp = "—";
                    root.weatherDesc = "Weather unavailable";
                }
            }
        }
    }

    PamContext {
        id: pam
        config: "login"
        onPamMessage: {
            if (responseRequired) {
                pam.respond(root.pendingPassword);
                root.pendingPassword = "";
            }
        }
        onCompleted: function(result) {
            root.authenticating = false;
            if (result === PamResult.Success) {
                root.statusText = "Unlocked";
                root.unlocking = true;
                unlockTimer.start();
            } else {
                root.pendingPassword = "";
                root.failed = true;
                root.statusText = result === PamResult.MaxTries
                    ? "Authentication limit reached. Try another method or wait."
                    : "Incorrect password. Try again.";
                // The entry surface keeps keyboard focus during retries.
            }
        }
        onError: function(error) {
            console.warn("DEYRA lock PAM error:", error);
            root.statusText = "Authentication error";
            root.failed = true;
            root.authenticating = false;
        }
    }

    // Keep the secure session lock engaged until the success animation finishes.
    Timer {
        id: unlockTimer
        interval: 260
        onTriggered: {
            sessionLock.locked = false;
            Qt.callLater(function() { Qt.quit(); });
        }
    }

    // WlSessionLock has one default surface Component. Services above belong
    // to Scope, never to the WlSessionLock default property.
    WlSessionLock {
        id: sessionLock
        locked: true
        WlSessionLockSurface {
        id: lockSurface
        color: "#08070b"
        property bool entered: false
        property real reveal: entered && !root.unlocking ? 1 : 0
        Behavior on reveal { NumberAnimation { duration: root.unlocking ? 230 : 360; easing.type: Easing.OutCubic } }

        Image {
            id: wallpaper
            anchors.fill: parent
            source: root.wallpaperPath.length ? "file://" + root.wallpaperPath : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            cache: false
        }

        MultiEffect {
            anchors.fill: parent
            source: wallpaper
            blurEnabled: true
            blur: lockSurface.reveal
            blurMax: 64
            blurMultiplier: 1.5
            brightness: -0.30 * lockSurface.reveal
            saturation: 1 - 0.18 * lockSurface.reveal
        }

        Rectangle {
            anchors.fill: parent
            opacity: lockSurface.reveal
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#50070910" }
                GradientStop { position: 0.55; color: "#99070910" }
                GradientStop { position: 1.0; color: "#cc070910" }
            }
        }

        // Upper-left: clock and date.
        Rectangle {
            id: clockPanel
            opacity: lockSurface.reveal
            scale: 0.96 + 0.04 * lockSurface.reveal
            width: Math.min(360, parent.width * 0.27)
            height: 196
            x: Math.max(42, parent.width * 0.046)
            y: Math.max(50, parent.height * 0.075)
            radius: 23
            color: "#78111018"
            border.width: 1
            border.color: "#44ffffff"

            Column {
                anchors.fill: parent
                anchors.margins: 25
                spacing: 12
                Text {
                    font.family: "Space Grotesk"
                    text: "LOCAL TIME"
                    color: "#e3a8c8"
                    font.pixelSize: 11
                    font.bold: true
                    font.letterSpacing: 2
                }
                Text {
                    font.family: "JetBrains Mono"
                    text: root.clockText
                    color: "#fff9fd"
                    font.pixelSize: 81
                    font.weight: Font.Light
                    font.letterSpacing: -3
                }
                Text {
                    font.family: "Manrope"
                    text: root.dateText
                    color: "#e1d4e0"
                    font.pixelSize: 16
                }
            }
        }

        // Lower-left: the same weather source as Control Center.
        Rectangle {
            id: weatherPanel
            opacity: lockSurface.reveal
            scale: 0.96 + 0.04 * lockSurface.reveal
            width: clockPanel.width
            height: 205
            x: clockPanel.x
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Math.max(48, parent.height * 0.08)
            radius: 23
            color: "#78111018"
            border.width: 1
            border.color: "#44ffffff"

            Column {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 10
                Text {
                    font.family: "Space Grotesk"
                    text: "WEATHER"
                    color: "#e3a8c8"
                    font.pixelSize: 11
                    font.bold: true
                    font.letterSpacing: 2
                }
                Row {
                    spacing: 13
                    Text {
                        text: "☁"
                        color: "#faf1fc"
                        font.pixelSize: 48
                    }
                    Text {
                        font.family: "JetBrains Mono"
                        text: root.weatherTemp
                        color: "#fff9fd"
                        font.pixelSize: 54
                        font.weight: Font.Light
                    }
                }
                Text {
                    font.family: "Manrope"
                    text: root.weatherDesc
                    color: "#f1e4ef"
                    font.pixelSize: 15
                    elide: Text.ElideRight
                    width: parent.width
                }
                Text {
                    font.family: "Manrope"
                    text: "WIND  " + root.weatherWind + "     HUMIDITY  " + root.weatherHumidity
                    color: "#c7b9c9"
                    font.pixelSize: 11
                }
            }
        }

        // Center: user image and the PAM-backed password entry.
        Rectangle {
            id: profileCard
            property real loginReveal: root.unlockVisible && !root.unlocking ? 1 : 0
            Behavior on loginReveal { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            opacity: lockSurface.reveal * loginReveal
            scale: 0.94 + 0.06 * loginReveal
            visible: opacity > 0
            enabled: root.unlockVisible && !root.unlocking
            width: Math.min(340, Math.max(270, parent.width * 0.26))
            height: 452
            anchors.centerIn: parent
            radius: 25
            color: "#af14121d"
            border.width: 1
            border.color: "#66e3a8c8"

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 13

                Item { Layout.preferredHeight: 5 }
                Rectangle {
                    Layout.preferredWidth: 136
                    Layout.preferredHeight: 136
                    Layout.alignment: Qt.AlignHCenter
                    radius: 68
                    color: "#352334"
                    clip: true
                    border.width: 2
                    border.color: "#e3a8c8"

                    Image {
                        id: lockAvatarImage
                        anchors.fill: parent
                        anchors.margins: 3
                        visible: false
                        source: root.profileAvatar.length > 0 ? "file://" + root.profileAvatar : ""
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        asynchronous: true
                    }
                    Rectangle {
                        id: lockAvatarMask
                        anchors.fill: lockAvatarImage
                        radius: width / 2
                        color: "white"
                        visible: false
                        layer.enabled: true
                    }
                    MultiEffect {
                        anchors.fill: lockAvatarImage
                        source: lockAvatarImage
                        maskEnabled: true
                        maskSource: lockAvatarMask
                        visible: root.profileAvatar.length > 0
                    }
                    Text {
                        font.family: "Manrope"
                        anchors.centerIn: parent
                        visible: root.profileAvatar.length === 0
                        text: root.profileName.slice(0, 1).toUpperCase()
                        color: "#e9bfd5"
                        font.pixelSize: 66
                        font.weight: Font.Light
                    }
                }
                Text {
                    font.family: "Manrope"
                    Layout.alignment: Qt.AlignHCenter
                    text: root.profileName
                    color: "#fff8fc"
                    font.pixelSize: 24
                    font.bold: true
                }
                Text {
                    font.family: "Space Grotesk"
                    Layout.alignment: Qt.AlignHCenter
                    text: "SESSION LOCKED"
                    color: "#bfaeba"
                    font.pixelSize: 10
                    font.letterSpacing: 2
                }
                TextField {
                    font.family: "Manrope"
                    id: passwordField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48
                    placeholderText: "Enter password"
                    echoMode: TextInput.Password
                    color: "#faf5f8"
                    placeholderTextColor: "#ab9bae"
                    horizontalAlignment: TextInput.AlignHCenter
                    enabled: !root.authenticating
                    onAccepted: {
                        const submitted = text;
                        text = "";
                        root.authenticate(submitted);
                    }
                    background: Rectangle {
                        radius: 12
                        color: "#322532"
                        border.width: 1
                        border.color: passwordField.activeFocus ? "#e3a8c8" : "#685365"
                    }
                }
                Button {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 41
                    text: root.authenticating ? "VERIFYING…" : "UNLOCK"
                    enabled: !root.authenticating
                    onClicked: {
                        const submitted = passwordField.text;
                        passwordField.text = "";
                        root.authenticate(submitted);
                    }
                    contentItem: Text {
                        font.family: "Manrope"
                        text: parent.text
                        color: "#261422"
                        font.bold: true
                        font.pixelSize: 12
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle { color: "#e3a8c8"; radius: 11 }
                }
                Text {
                    font.family: "Manrope"
                    Layout.fillWidth: true
                    text: root.statusText
                    color: root.failed ? "#ff9eae" : "#a99dab"
                    font.pixelSize: 11
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }
                Item { Layout.fillHeight: true }
            }
        }

        // Right: fully local calendar, with month navigation.
        Rectangle {
            id: calendarPanel
            opacity: lockSurface.reveal
            scale: 0.96 + 0.04 * lockSurface.reveal
            width: Math.min(330, parent.width * 0.25)
            height: 430
            anchors.right: parent.right
            anchors.rightMargin: Math.max(40, parent.width * 0.046)
            anchors.verticalCenter: parent.verticalCenter
            radius: 23
            color: "#78111018"
            border.width: 1
            border.color: "#44ffffff"

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 21
                spacing: 13
                Text {
                    font.family: "Space Grotesk"
                    text: "CALENDAR"
                    color: "#e3a8c8"
                    font.pixelSize: 11
                    font.bold: true
                    font.letterSpacing: 2
                }
                RowLayout {
                    Layout.fillWidth: true
                    Button {
                        text: "‹"
                        onClicked: root.shiftMonth(-1)
                        background: Rectangle { radius: 8; color: "#332837" }
                        contentItem: Text { font.family: "Manrope"; text: parent.text; color: "#f9eaf2"; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 18 }
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        font.family: "Space Grotesk"
                        text: Qt.locale("en_US").toString(root.calendarMonth, "MMMM yyyy")
                        color: "#fbf0f9"
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Item { Layout.fillWidth: true }
                    Button {
                        text: "›"
                        onClicked: root.shiftMonth(1)
                        background: Rectangle { radius: 8; color: "#332837" }
                        contentItem: Text { font.family: "Manrope"; text: parent.text; color: "#f9eaf2"; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 18 }
                    }
                }
                GridLayout {
                    columns: 7
                    columnSpacing: 5
                    rowSpacing: 8
                    Layout.alignment: Qt.AlignHCenter
                    Repeater {
                        model: ["M", "T", "W", "T", "F", "S", "S"]
                        delegate: Text {
                            font.family: "Manrope"
                            required property var modelData
                            text: modelData
                            color: "#a99dab"
                            font.pixelSize: 11
                            horizontalAlignment: Text.AlignHCenter
                            Layout.preferredWidth: 32
                        }
                    }
                    Repeater {
                        model: root.calendarDays
                        delegate: Rectangle {
                            required property var modelData
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: 10
                            property bool isToday: modelData === new Date().getDate()
                                && root.calendarMonth.getMonth() === new Date().getMonth()
                                && root.calendarMonth.getFullYear() === new Date().getFullYear()
                            color: isToday ? "#d8a6c2" : "transparent"
                            Text {
                                font.family: "Manrope"
                                anchors.centerIn: parent
                                text: modelData === 0 ? "" : String(modelData)
                                color: parent.isToday ? "#261422" : "#f2e5f1"
                                font.bold: parent.isToday
                                font.pixelSize: 12
                            }
                        }
                    }
                }
                Item { Layout.fillHeight: true }
                Text {
                    font.family: "Space Grotesk"
                    text: "LOCAL CALENDAR"
                    color: "#a99dab"
                    font.pixelSize: 10
                    Layout.alignment: Qt.AlignHCenter
                }
            }
        }

        Text {
            font.family: "Space Grotesk"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 42
            text: "PRESS ENTER TO UNLOCK"
            color: "#f9eaf2"
            font.pixelSize: 13
            font.letterSpacing: 2
            opacity: root.unlockVisible ? 0 : lockSurface.reveal
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }

        Item {
            id: lockKeys
            anchors.fill: parent
            focus: true
            Keys.onPressed: function(event) {
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !root.unlocking) {
                    event.accepted = true;
                    root.unlockVisible = true;
                    Qt.callLater(function() { passwordField.forceActiveFocus(); });
                }
            }
        }

        Component.onCompleted: Qt.callLater(function() {
            lockSurface.entered = true;
            lockKeys.forceActiveFocus();
        })

        Shortcut {
            sequence: "Escape"
            context: Qt.ApplicationShortcut
            onActivated: {
                if (!root.authenticating && !root.unlocking) {
                    root.unlockVisible = false;
                    lockKeys.forceActiveFocus();
                    passwordField.text = "";
                    root.failed = false;
                    root.statusText = "ENTER YOUR PASSWORD";
                }
            }
        }

        }
    }
}
