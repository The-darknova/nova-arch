import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  property var allPlugins: []
  property var filteredPlugins: []
  property string filterTab: "all"
  property string searchText: ""
  property string installInput: ""
  property string statusMsg: ""
  property bool busy: false

  function open(payloadJson) {
    root.opened = true
    root.statusMsg = ""
    reloadList()
    Qt.callLater(function() { searchField.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function") {
      root.shell.hide((root.manifest && root.manifest.id) || "novaarch.plugins")
    }
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function reloadList() {
    if (!listProc.running) listProc.running = true
  }

  function applyFilter() {
    var q = String(root.searchText || "").trim().toLowerCase()
    var out = []
    for (var i = 0; i < root.allPlugins.length; i++) {
      var p = root.allPlugins[i]
      if (!p) continue
      if (root.filterTab === "user" && p.firstParty) continue
      if (root.filterTab === "builtin" && !p.firstParty) continue
      if (root.filterTab === "enabled" && !p.enabled) continue
      if (q.length > 0) {
        var hay = (String(p.id || "") + " " + String(p.name || "") + " " + String(p.description || "")).toLowerCase()
        if (hay.indexOf(q) === -1) continue
      }
      out.push(p)
    }
    root.filteredPlugins = out
  }

  function runAction(cmdArgs, label) {
    if (actionProc.running) return
    root.busy = true
    root.statusMsg = label || "Working..."
    actionProc.command = cmdArgs
    actionProc.running = true
  }

  Process {
    id: listProc
    command: ["novaarch-plugin", "list", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || "[]"))
          root.allPlugins = Array.isArray(parsed) ? parsed : []
        } catch (e) {
          root.allPlugins = []
        }
        root.applyFilter()
      }
    }
  }

  Process {
    id: actionProc
    stdout: StdioCollector {
      onStreamFinished: {
        var s = String(text || "").trim()
        if (s.length > 0) root.statusMsg = s.split("\n").slice(-1)[0]
      }
    }
    stderr: StdioCollector {
      onStreamFinished: {
        var e = String(text || "").trim()
        if (e.length > 0) root.statusMsg = e.split("\n").slice(-1)[0]
      }
    }
    onExited: function(exitCode) {
      root.busy = false
      if (exitCode === 0 && root.statusMsg === "Working...") root.statusMsg = "Done"
      root.reloadList()
    }
  }

  component SmallBtn: Rectangle {
    property string label: ""
    property bool active: false
    property bool danger: false
    signal clicked()

    implicitWidth: Math.max(Style.space(28), btnText.implicitWidth + Style.space(14))
    implicitHeight: Style.space(26)
    radius: Style.cornerRadius
    color: danger
      ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.18)
      : (active
        ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08))
    border.width: 1
    border.color: danger
      ? Commons.Color.urgent
      : (active ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16))

    Text {
      id: btnText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: label
      color: danger ? Commons.Color.urgent : (active ? Commons.Color.accent : Commons.Color.popups.text)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: active
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: parent.clicked()
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownLayer: WlrLayer.Overlay
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "novaarch-plugins"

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
        width: Math.min(Style.space(760), panel.width - Style.gapsOut * 2)
        height: Math.min(Style.space(620), panel.height - Style.gapsOut * 2)
        radius: Style.cornerRadius
        fillColor: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

        MouseArea { anchors.fill: parent }

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.space(16)
          spacing: Style.space(10)

          // Header
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)
            Text {
              textFormat: Text.PlainText
              text: "Widgets & Plugins"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.heading
              font.bold: true
            }
            Rectangle {
              implicitWidth: countTxt.implicitWidth + Style.space(12)
              implicitHeight: Style.space(22)
              radius: height / 2
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
              Text {
                id: countTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: String(root.filteredPlugins.length)
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
            Item { Layout.fillWidth: true }
            SmallBtn {
              label: "Reload"
              onClicked: root.runAction(["novaarch-shell", "reload"], "Reloading plugins...")
            }
            SmallBtn {
              label: "Update All"
              onClicked: root.runAction(["novaarch-plugin", "update"], "Updating git plugins...")
            }
            SmallBtn {
              label: "󰅖"
              onClicked: root.dismiss()
            }
          }

          // Search + filter tabs
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)
            Rectangle {
              Layout.fillWidth: true
              implicitHeight: Style.space(32)
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
              border.width: 1
              border.color: searchField.activeFocus ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              TextInput {
                id: searchField
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: TextInput.AlignVCenter
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                onTextChanged: { root.searchText = text; root.applyFilter() }
              }
              Text {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: "Filter widgets and plugins..."
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                visible: searchField.text.length === 0
              }
            }
            SmallBtn { label: "All"; active: root.filterTab === "all"; onClicked: { root.filterTab = "all"; root.applyFilter() } }
            SmallBtn { label: "User"; active: root.filterTab === "user"; onClicked: { root.filterTab = "user"; root.applyFilter() } }
            SmallBtn { label: "Built-in"; active: root.filterTab === "builtin"; onClicked: { root.filterTab = "builtin"; root.applyFilter() } }
            SmallBtn { label: "Enabled"; active: root.filterTab === "enabled"; onClicked: { root.filterTab = "enabled"; root.applyFilter() } }
          }

          // Install from Git URL or local folder
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)
            Rectangle {
              Layout.fillWidth: true
              implicitHeight: Style.space(32)
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
              border.width: 1
              border.color: installField.activeFocus ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              TextInput {
                id: installField
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: TextInput.AlignVCenter
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                onAccepted: {
                  var src = text.trim()
                  if (src.length > 0) {
                    root.runAction(["novaarch-plugin", "add", src, "--enable", "--yes"], "Installing " + src + "...")
                    text = ""
                  }
                }
              }
              Text {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: "Install from git URL or local folder..."
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                visible: installField.text.length === 0
              }
            }
            SmallBtn {
              label: "Install"
              active: true
              onClicked: {
                var src = installField.text.trim()
                if (src.length > 0) {
                  root.runAction(["novaarch-plugin", "add", src, "--enable", "--yes"], "Installing " + src + "...")
                  installField.text = ""
                }
              }
            }
          }

          Text {
            Layout.fillWidth: true
            visible: root.statusMsg.length > 0
            textFormat: Text.PlainText
            text: root.statusMsg
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          PanelSeparator { Layout.fillWidth: true }

          // Plugin list
          ListView {
            id: listView
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Style.space(6)
            model: root.filteredPlugins

            delegate: Rectangle {
              required property var modelData
              readonly property bool isWidget: Array.isArray(modelData.kinds) && modelData.kinds.indexOf("bar-widget") !== -1
              width: listView.width
              implicitHeight: Style.space(58)
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, modelData.enabled ? 0.08 : 0.04)
              border.width: 1
              border.color: modelData.enabled
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.4)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1)

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                spacing: Style.space(8)

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(2)
                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: String(modelData.name || modelData.id || "")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: true
                    elide: Text.ElideRight
                  }
                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: String(modelData.id || "") + "  ·  " + (Array.isArray(modelData.kinds) ? modelData.kinds.join(", ") : "") + "  ·  " + (modelData.firstParty ? "built-in" : "user")
                    color: Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                // Placement buttons for enabled bar widgets
                Row {
                  spacing: Style.space(4)
                  visible: modelData.enabled && isWidget
                  SmallBtn { label: "L"; onClicked: root.runAction(["novaarch-bar", "move", String(modelData.id), "--section", "left"], "Moved left") }
                  SmallBtn { label: "C"; onClicked: root.runAction(["novaarch-bar", "move", String(modelData.id), "--section", "center"], "Moved center") }
                  SmallBtn { label: "R"; onClicked: root.runAction(["novaarch-bar", "move", String(modelData.id), "--section", "right"], "Moved right") }
                }

                SmallBtn {
                  label: modelData.enabled ? "Disable" : "Enable"
                  active: modelData.enabled
                  onClicked: {
                    var id = String(modelData.id)
                    if (modelData.enabled) root.runAction(["novaarch-plugin", "disable", id], "Disabling " + id + "...")
                    else root.runAction(["novaarch-plugin", "enable", id], "Enabling " + id + "...")
                  }
                }

                SmallBtn {
                  visible: !modelData.firstParty
                  label: "Remove"
                  danger: true
                  onClicked: root.runAction(["novaarch-plugin", "remove", String(modelData.id), "--yes"], "Removing " + String(modelData.id) + "...")
                }
              }
            }
          }
        }
      }
    }
  }
}
