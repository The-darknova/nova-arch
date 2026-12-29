import QtQuick
import qs.Ui

BarWidget {
  id: root
  moduleName: "novaarch.dashboard"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰕮"
    tooltipText: "Dashboard & Control Center"
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function") {
          root.bar.shell.toggle("novaarch.dashboard", "{}")
        } else if (root.bar) {
          root.bar.run("novaarch-shell ipc shell toggle novaarch.dashboard")
        }
      }
    }
  }
}
