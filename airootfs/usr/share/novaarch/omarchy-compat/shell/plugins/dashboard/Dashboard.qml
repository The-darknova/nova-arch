import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  // Live telemetry state (polled only while opened)
  property int cpuPct: 0
  property int ramPct: 0
  property string ramText: "0 / 0 GiB"
  property int diskPct: 0
  property string diskText: "0 / 0 GiB"
  property int tempC: -1
  property string uptimeText: ""
  property string hostText: ""
  property string userText: Quickshell.env("USER") || "user"

  // Slider state
  property int volumePct: 0
  property bool volumeMuted: false
  property int brightnessPct: 0
  property bool hasBrightness: false

  // Quick toggles state
  property bool wifiOn: false
  property bool btOn: false
  property bool tsOn: false
  property bool nightOn: false
  property bool dndOn: false

  // Previous /proc/stat totals for delta CPU calculation
  property double prevTotal: 0
  property double prevIdle: 0

  readonly property var activePlayer: {
    var players = Mpris.players.values
    for (var i = 0; i < players.length; i++) {
      if (players[i] && players[i].isPlaying) return players[i]
    }
    return players.length > 0 ? players[0] : null
  }
  readonly property bool hasBattery: !!(UPower.displayDevice && UPower.displayDevice.isPresent)
  readonly property int batteryPct: hasBattery ? Math.round((UPower.displayDevice.percentage || 0) * 100) : -1

  function open(payloadJson) {
    root.opened = true
    refreshAll()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function") {
      root.shell.hide((root.manifest && root.manifest.id) || "novaarch.dashboard")
    }
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function refreshAll() {
    if (!telemetryProc.running) telemetryProc.running = true
    if (!controlsProc.running) controlsProc.running = true
  }

  function runCmd(cmd) {
    Quickshell.execDetached(["bash", "-lc", cmd])
    refreshTimer.restart()
  }

  Timer {
    id: pollTimer
    interval: 2000
    repeat: true
    running: root.opened
    onTriggered: root.refreshAll()
  }

  Timer {
    id: refreshTimer
    interval: 350
    repeat: false
    onTriggered: if (root.opened) root.refreshAll()
  }

  Process {
    id: telemetryProc
    command: [
      "bash", "-c",
      "head -n1 /proc/stat; " +
      "awk '/MemTotal:/{t=$2} /MemAvailable:/{a=$2} END{printf \"MEM %d %d\\n\", t, a}' /proc/meminfo; " +
      "df -BG / | awk 'NR==2{gsub(/G/,\"\",$2); gsub(/G/,\"\",$3); gsub(/%/,\"\",$5); printf \"DISK %s %s %s\\n\", $3, $2, $5}'; " +
      "t=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | head -n1); printf \"TEMP %s\\n\" \"${t:-0}\"; " +
      "printf \"UP %s\\n\" \"$(uptime -p 2>/dev/null | sed 's/^up //')\"; " +
      "printf \"HOST %s\\n\" \"$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null)\""
    ]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
          var line = lines[i].trim()
          if (line.indexOf("cpu ") === 0) {
            var p = line.split(/\s+/)
            if (p.length >= 5) {
              var total = 0
              for (var j = 1; j < Math.min(p.length, 9); j++) total += Number(p[j]) || 0
              var idle = (Number(p[4]) || 0) + (Number(p[5]) || 0)
              if (root.prevTotal > 0 && total > root.prevTotal) {
                var dTotal = total - root.prevTotal
                var dIdle = idle - root.prevIdle
                root.cpuPct = Math.max(0, Math.min(100, Math.round((1 - dIdle / dTotal) * 100)))
              }
              root.prevTotal = total
              root.prevIdle = idle
            }
          } else if (line.indexOf("MEM ") === 0) {
            var m = line.split(/\s+/)
            var totalKb = Number(m[1]) || 0
            var availKb = Number(m[2]) || 0
            if (totalKb > 0) {
              var usedKb = totalKb - availKb
              root.ramPct = Math.round((usedKb / totalKb) * 100)
              root.ramText = (usedKb / 1048576).toFixed(1) + " / " + (totalKb / 1048576).toFixed(1) + " GiB"
            }
          } else if (line.indexOf("DISK ") === 0) {
            var d = line.split(/\s+/)
            root.diskText = (d[1] || "0") + " / " + (d[2] || "0") + " GiB"
            root.diskPct = Number(d[3]) || 0
          } else if (line.indexOf("TEMP ") === 0) {
            var rawT = Number(line.slice(5).trim()) || 0
            root.tempC = rawT > 1000 ? Math.round(rawT / 1000) : (rawT > 0 ? Math.round(rawT) : -1)
          } else if (line.indexOf("UP ") === 0) {
            root.uptimeText = line.slice(3).trim()
          } else if (line.indexOf("HOST ") === 0) {
            root.hostText = line.slice(5).trim()
          }
        }
      }
    }
  }

  Process {
    id: controlsProc
    command: [
      "bash", "-c",
      "printf \"VOL %s\\n\" \"$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.00')\"; " +
      "if command -v brightnessctl >/dev/null 2>&1 && brightnessctl -m 2>/dev/null | grep -q .; then " +
      "  printf \"BRI %s\\n\" \"$(brightnessctl -m 2>/dev/null | head -n1 | cut -d, -f4 | tr -d '%')\"; " +
      "else printf \"BRI none\\n\"; fi; " +
      "printf \"WIFI %s\\n\" \"$(nmcli radio wifi 2>/dev/null || echo disabled)\"; " +
      "printf \"BT %s\\n\" \"$(bluetoothctl show 2>/dev/null | awk '/Powered:/{print $2; exit}')\"; " +
      "if command -v tailscale >/dev/null 2>&1 && tailscale status >/dev/null 2>&1; then printf \"TS on\\n\"; else printf \"TS off\\n\"; fi; " +
      "if pgrep -x hyprsunset >/dev/null 2>&1; then printf \"NIGHT on\\n\"; else printf \"NIGHT off\\n\"; fi; " +
      "printf \"DND %s\\n\" \"$(novaarch-shell ipc notifications isDnd 2>/dev/null || echo off)\""
    ]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
          var line = lines[i].trim()
          if (line.indexOf("VOL ") === 0) {
            var vPart = line.slice(4)
            root.volumeMuted = vPart.indexOf("[MUTED]") !== -1
            var vm = vPart.match(/([0-9]+\.[0-9]+)/)
            if (vm) root.volumePct = Math.round(Number(vm[1]) * 100)
          } else if (line.indexOf("BRI ") === 0) {
            var bVal = line.slice(4).trim()
            if (bVal === "none" || bVal === "") {
              root.hasBrightness = false
            } else {
              root.hasBrightness = true
              root.brightnessPct = Math.max(0, Math.min(100, Number(bVal) || 0))
            }
          } else if (line.indexOf("WIFI ") === 0) {
            root.wifiOn = line.slice(5).trim() === "enabled"
          } else if (line.indexOf("BT ") === 0) {
            root.btOn = line.slice(3).trim() === "yes"
          } else if (line.indexOf("TS ") === 0) {
            root.tsOn = line.slice(3).trim() === "on"
          } else if (line.indexOf("NIGHT ") === 0) {
            root.nightOn = line.slice(6).trim() === "on"
          } else if (line.indexOf("DND ") === 0) {
            root.dndOn = line.slice(4).trim() === "on"
          }
        }
      }
    }
  }

  component MetricBar: Column {
    property string label: ""
    property string detail: ""
    property int percent: 0
    width: parent.width
    spacing: Style.space(4)

    Row {
      width: parent.width
      Text {
        textFormat: Text.PlainText
        text: label
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }
      Item { width: Math.max(4, parent.width - parent.children[0].implicitWidth - parent.children[2].implicitWidth); height: 1 }
      Text {
        textFormat: Text.PlainText
        text: detail
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
    Rectangle {
      width: parent.width
      height: Style.space(6)
      radius: height / 2
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      Rectangle {
        width: parent.width * Math.max(0, Math.min(1, percent / 100))
        height: parent.height
        radius: height / 2
        color: percent >= 85 ? Commons.Color.urgent : Commons.Color.accent
        Behavior on width {
          NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
        }
      }
    }
  }

  component ToggleTile: Rectangle {
    property string icon: ""
    property string label: ""
    property bool active: false
    signal triggered()

    radius: Style.cornerRadius
    implicitHeight: Style.space(52)
    color: active
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
    border.width: 1
    border.color: active
      ? Commons.Color.accent
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)
      Text {
        textFormat: Text.PlainText
        text: icon
        color: active ? Commons.Color.accent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.iconLarge
      }
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: label
        elide: Text.ElideRight
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: active
      }
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: triggered()
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownLayer: WlrLayer.Overlay
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "novaarch-dashboard"

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
      }
    }

    FocusScope {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: root.dismiss()

      BorderSurface {
        id: card
        anchors.centerIn: parent
        width: Math.min(Style.space(480), panel.width - Style.gapsOut * 2)
        implicitHeight: bodyCol.implicitHeight + Style.space(32)
        radius: Style.cornerRadius
        fillColor: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

        MouseArea {
          anchors.fill: parent
          // Swallow clicks inside the card so they don't hit the backdrop scrim
        }

        ColumnLayout {
          id: bodyCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(16)
          spacing: Style.space(12)

          // Header
          RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(2)
              Text {
                textFormat: Text.PlainText
                text: Qt.formatDateTime(new Date(), "HH:mm  ·  ddd d MMM")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
                font.bold: true
              }
              Text {
                textFormat: Text.PlainText
                text: root.userText + (root.hostText ? "@" + root.hostText : "") + (root.uptimeText ? "  ·  up " + root.uptimeText : "")
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
            Rectangle {
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "󰏗"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.icon
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.dismiss()
                  root.runCmd("novaarch-shell ipc shell toggle novaarch.plugins")
                }
              }
            }
            Rectangle {
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "󰅖"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.icon
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.dismiss()
              }
            }
          }

          // Theme chips
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)
            Repeater {
              model: [
                { label: "Zero Day", cmd: "novaarch-theme zero-day" },
                { label: "Horizon", cmd: "novaarch-theme event-horizon" },
                { label: "Singularity", cmd: "novaarch-theme singularity" },
                { label: "Tokyo", cmd: "novaarch-theme tokyo-night" },
                { label: "Wallpaper", cmd: "novaarch-wallpaper pick" }
              ]
              delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: Style.space(26)
                radius: Style.cornerRadius
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
                border.width: 1
                border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (modelData.label === "Wallpaper") root.dismiss()
                    root.runCmd(modelData.cmd)
                  }
                }
              }
            }
          }

          PanelSeparator { Layout.fillWidth: true }

          // Live telemetry
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)
            MetricBar {
              Layout.fillWidth: true
              label: "CPU"
              detail: root.cpuPct + "%"
              percent: root.cpuPct
            }
            MetricBar {
              Layout.fillWidth: true
              label: "RAM"
              detail: root.ramPct + "%  (" + root.ramText + ")"
              percent: root.ramPct
            }
            MetricBar {
              Layout.fillWidth: true
              label: "Disk /"
              detail: root.diskPct + "%  (" + root.diskText + ")"
              percent: root.diskPct
            }
            MetricBar {
              Layout.fillWidth: true
              visible: root.hasBattery || root.tempC > 0
              label: root.hasBattery ? "Battery" : "CPU Temp"
              detail: root.hasBattery ? root.batteryPct + "%" : root.tempC + "°C"
              percent: root.hasBattery ? root.batteryPct : Math.max(0, Math.min(100, root.tempC))
            }
          }

          PanelSeparator { Layout.fillWidth: true }

          // Media card
          Rectangle {
            Layout.fillWidth: true
            implicitHeight: Style.space(64)
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)

            RowLayout {
              anchors.fill: parent
              anchors.margins: Style.space(10)
              spacing: Style.space(10)

              Rectangle {
                width: Style.space(44)
                height: Style.space(44)
                radius: Style.cornerRadius
                clip: true
                color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
                Image {
                  anchors.fill: parent
                  fillMode: Image.PreserveAspectCrop
                  source: root.activePlayer && root.activePlayer.trackArtUrl ? root.activePlayer.trackArtUrl : ""
                  visible: status === Image.Ready
                }
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "󰝚"
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.iconLarge
                  visible: !(root.activePlayer && root.activePlayer.trackArtUrl)
                }
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: Style.space(2)
                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: root.activePlayer && root.activePlayer.trackTitle ? root.activePlayer.trackTitle : "Nothing playing"
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                }
                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: root.activePlayer && root.activePlayer.trackArtist ? root.activePlayer.trackArtist : "MPRIS media player"
                  color: Commons.Color.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              Row {
                spacing: Style.space(4)
                visible: !!root.activePlayer
                Rectangle {
                  width: Style.space(28); height: Style.space(28); radius: Style.cornerRadius
                  color: "transparent"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "󰒮"; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.icon }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canGoPrevious) root.activePlayer.previous() }
                }
                Rectangle {
                  width: Style.space(28); height: Style.space(28); radius: Style.cornerRadius
                  color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: root.activePlayer && root.activePlayer.isPlaying ? "󰏤" : "󰐊"; color: Commons.Color.accent; font.family: Style.font.family; font.pixelSize: Style.font.icon }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canTogglePlaying) root.activePlayer.togglePlaying() }
                }
                Rectangle {
                  width: Style.space(28); height: Style.space(28); radius: Style.cornerRadius
                  color: "transparent"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "󰒭"; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.icon }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canGoNext) root.activePlayer.next() }
                }
              }
            }
          }

          // Sliders
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)
            Text {
              textFormat: Text.PlainText
              text: root.volumeMuted ? "" : ""
              color: root.volumeMuted ? Commons.Color.urgent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.icon
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.runCmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle")
              }
            }
            PanelSlider {
              Layout.fillWidth: true
              from: 0
              to: 150
              value: root.volumePct
              onMoved: function(v) {
                var pct = Math.round(v)
                root.volumePct = pct
                root.runCmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ " + pct + "%")
              }
            }
            Text {
              textFormat: Text.PlainText
              text: root.volumePct + "%"
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              Layout.preferredWidth: Style.space(34)
              horizontalAlignment: Text.AlignRight
            }
          }

          RowLayout {
            Layout.fillWidth: true
            visible: root.hasBrightness
            spacing: Style.space(8)
            Text {
              textFormat: Text.PlainText
              text: "󰍹"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.icon
            }
            PanelSlider {
              Layout.fillWidth: true
              from: 1
              to: 100
              value: root.brightnessPct
              onMoved: function(v) {
                var pct = Math.round(v)
                root.brightnessPct = pct
                root.runCmd("brightnessctl set " + pct + "%")
              }
            }
            Text {
              textFormat: Text.PlainText
              text: root.brightnessPct + "%"
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              Layout.preferredWidth: Style.space(34)
              horizontalAlignment: Text.AlignRight
            }
          }

          // Quick Toggles 2x3 Grid
          GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Style.space(8)
            rowSpacing: Style.space(8)

            ToggleTile {
              Layout.fillWidth: true
              icon: root.wifiOn ? "󰖩" : "󰖪"
              label: "Wi-Fi"
              active: root.wifiOn
              onTriggered: root.runCmd("nmcli radio wifi " + (root.wifiOn ? "off" : "on"))
            }
            ToggleTile {
              Layout.fillWidth: true
              icon: root.btOn ? "󰂯" : "󰂲"
              label: "Bluetooth"
              active: root.btOn
              onTriggered: root.runCmd("bluetoothctl power " + (root.btOn ? "off" : "on"))
            }
            ToggleTile {
              Layout.fillWidth: true
              icon: "󰒄"
              label: "Tailscale"
              active: root.tsOn
              onTriggered: root.runCmd(root.tsOn ? "tailscale down" : "tailscale up")
            }
            ToggleTile {
              Layout.fillWidth: true
              icon: "󰖔"
              label: "Night Light"
              active: root.nightOn
              onTriggered: root.runCmd("omarchy-toggle-nightlight")
            }
            ToggleTile {
              Layout.fillWidth: true
              icon: root.dndOn ? "󰂛" : "󰂚"
              label: "Do Not Disturb"
              active: root.dndOn
              onTriggered: root.runCmd("novaarch-shell ipc notifications toggleDnd")
            }
            ToggleTile {
              Layout.fillWidth: true
              icon: "󰸉"
              label: "Wallpaper"
              active: false
              onTriggered: {
                root.dismiss()
                root.runCmd("novaarch-wallpaper pick")
              }
            }
          }
        }
      }
    }
  }
}
