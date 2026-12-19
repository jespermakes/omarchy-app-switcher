import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property int selectedIndex: 0
  property var apps: []
  property bool ignoreTab: false
  property string pendingAddress: ""
  property string pendingClass: ""
  property string pendingWorkspace: ""
  property string pendingMonitor: ""
  // The pointer selects an icon only once it moves. The panel opens under a
  // still pointer, and a hover from that alone would steal the selection.
  property bool pointerSeen: false
  property point pointerStart: Qt.point(0, 0)
  property bool pointerMoved: false

  readonly property int iconSize: Style.space(56)
  readonly property int cellSize: Style.space(76)
  readonly property int pad: Style.space(18)

  function parsePayload(raw) {
    try { return JSON.parse(raw || "{}") } catch (e) { return ({}) }
  }

  function iconFor(appId, title) {
    var library = root.shell && root.shell.appLibrary
    var id = String(appId || "").toLowerCase()
    var wantTitle = String(title || "").toLowerCase()
    var entries = DesktopEntries.applications.values || []
    var icon = id === "org.omarchy.agent" ? "omarchy-agent" : (appId || "application-x-executable")

    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      var eid = String(entry.id || "").toLowerCase()
      var wm = String(entry.startupWmClass || entry.wmClass || "").toLowerCase()
      var name = String(entry.name || "").toLowerCase()
      if ((eid && (eid === id || id.indexOf(eid) !== -1 || eid.indexOf(id) !== -1))
          || (wm && (wm === id || id.indexOf(wm) !== -1))
          || (wantTitle && name === wantTitle)) {
        icon = entry.icon || icon
        break
      }
    }

    if (library && typeof library.iconSource === "function")
      return library.iconSource(icon)
    return Quickshell.iconPath(icon || "application-x-executable", true)
  }

  // Most recently used windows first, newest at index 0 (addresses without
  // "0x"). Kept live from Hyprland's active window, so a plain Super+Tab goes
  // back to the app you came from, like Alt+Tab on Windows and Cmd+Tab on a Mac.
  property var recentAddresses: []

  function normAddress(address) {
    var a = String(address || "").toLowerCase()
    if (a.indexOf("address:") === 0) a = a.slice(8)
    if (a.indexOf("0x") === 0) a = a.slice(2)
    return a
  }

  function noteActive() {
    var active = null
    try { active = Hyprland.activeToplevel } catch (e) { active = null }
    if (!active) return
    var addr = root.normAddress(active.address || (active.lastIpcObject || {}).address)
    if (!addr) return
    var list = root.recentAddresses.filter(function(a) { return a !== addr })
    list.unshift(addr)
    if (list.length > 100) list.length = 100
    root.recentAddresses = list
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() { root.noteActive() }
  }

  Component.onCompleted: root.noteActive()

  function collectApps() {
    var toplevels = []
    try { toplevels = Hyprland.toplevels.values || [] } catch (e) { toplevels = [] }

    // Rank every window: by our own recent list first, then by Hyprland's
    // focusHistoryID (covers windows focused before the shell loaded), then
    // by the order Hyprland lists them.
    var windows = []
    for (var i = 0; i < toplevels.length; i++) {
      var top = toplevels[i]
      if (!top) continue
      var ipc = top.lastIpcObject || {}
      if (ipc.mapped === false || ipc.hidden === true) continue
      var appId = String(ipc["class"] || ipc.initialClass || top.title || "")
      if (!appId) continue
      var addr = root.normAddress(top.address || ipc.address)
      var recent = root.recentAddresses.indexOf(addr)
      var history = Number(ipc.focusHistoryID)
      windows.push({
        top: top, ipc: ipc, appId: appId, pos: i,
        recent: recent < 0 ? 1e9 : recent,
        history: isNaN(history) || history < 0 ? 1e9 : history
      })
    }
    windows.sort(function(a, b) {
      return (a.recent - b.recent) || (a.history - b.history) || (a.pos - b.pos)
    })

    // One icon per app, pointing at that app's most recently used window.
    var order = []
    var byId = ({})
    for (var w = 0; w < windows.length; w++) {
      var win = windows[w]
      if (byId[win.appId]) continue
      byId[win.appId] = true
      var ws = win.ipc.workspace || {}
      var title = String(win.ipc.title || win.top.title || "")
      order.push({
        appId: win.appId,
        name: title || win.appId,
        icon: root.iconFor(win.appId, title),
        address: String(win.top.address || win.ipc.address || ""),
        workspace: String(ws.name || ws.id || ""),
        monitor: win.ipc.monitor
      })
    }

    var active = null
    try { active = Hyprland.activeToplevel } catch (e) { active = null }
    if (active) {
      var activeIpc = active.lastIpcObject || {}
      var activeId = String(activeIpc["class"] || activeIpc.initialClass || "")
      for (var j = 0; j < order.length; j++) {
        if (order[j].appId === activeId) {
          order.unshift(order.splice(j, 1)[0])
          break
        }
      }
    }

    root.apps = order
    appModel.clear()
    for (var k = 0; k < order.length; k++) {
      appModel.append({
        appId: order[k].appId,
        name: order[k].name,
        icon: order[k].icon
      })
    }
  }

  function monitorName(id) {
    if (id === undefined || id === null || id === "") return ""
    try {
      var values = Hyprland.monitors.values || []
      for (var i = 0; i < values.length; i++) {
        if (Number(values[i].id) === Number(id) || String(values[i].name) === String(id))
          return String(values[i].name)
      }
    } catch (e) {}
    return String(id)
  }

  function dispatchLua(lua) {
    Util.execDetached("hyprctl dispatch " + Util.shellQuote(lua))
    if (Hyprland && typeof Hyprland.dispatch === "function") {
      try { Hyprland.dispatch(lua) } catch (e) {}
    }
  }

  function dispatchFocus(address, appId, workspace, monitor) {
    var addr = String(address || "")
    if (addr.indexOf("address:") === 0) addr = addr.slice(8)
    if (addr && addr.indexOf("0x") !== 0 && addr.indexOf("0X") !== 0)
      addr = "0x" + addr
    var mon = root.monitorName(monitor)
    if (mon)
      root.dispatchLua("hl.dsp.focus({ monitor = \"" + mon + "\" })")
    if (workspace)
      root.dispatchLua("hl.dsp.focus({ workspace = \"" + String(workspace) + "\" })")
    if (addr)
      root.dispatchLua("hl.dsp.focus({ window = \"address:" + addr + "\" })")
    else if (appId)
      root.dispatchLua("hl.dsp.focus({ window = \"class:" + String(appId).replace(/"/g, "") + "\" })")
    // Floating workspaces: focus alone leaves the window behind the others.
    root.dispatchLua("hl.dsp.window.bring_to_top()")
  }

  function rememberSelection() {
    var app = root.apps[root.selectedIndex]
    root.pendingAddress = app ? String(app.address || "") : ""
    root.pendingClass = app ? String(app.appId || "") : ""
    root.pendingWorkspace = app ? String(app.workspace || "") : ""
    root.pendingMonitor = app ? app.monitor : ""
  }

  function pointerMovedTo(x, y) {
    if (root.pointerMoved) return true
    if (!root.pointerSeen) {
      root.pointerSeen = true
      root.pointerStart = Qt.point(x, y)
      return false
    }
    if (Math.abs(x - root.pointerStart.x) + Math.abs(y - root.pointerStart.y) > 4)
      root.pointerMoved = true
    return root.pointerMoved
  }

  function cycle(delta) {
    if (appModel.count === 0) return
    root.selectedIndex = (root.selectedIndex + delta + appModel.count) % appModel.count
  }

  function beginOpen(delta) {
    if (root.shell && root.shell.appLibrary && typeof root.shell.appLibrary.refreshIcons === "function")
      root.shell.appLibrary.refreshIcons()
    root.collectApps()
    root.pointerSeen = false
    root.pointerMoved = false
    root.selectedIndex = delta < 0
      ? Math.max(0, appModel.count - 1)
      : (appModel.count > 1 ? 1 : 0)
    root.opened = true
    root.ignoreTab = true
    ignoreTimer.restart()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function commitSwitch() {
    if (!root.opened) return
    root.rememberSelection()
    root.dismiss()
    switchTimer.restart()
  }

  function open(payloadJson) {
    var payload = root.parsePayload(payloadJson)
    var action = String(payload.action || "next")

    if (action === "confirm") {
      root.commitSwitch()
      return
    }
    if (action === "cancel") {
      root.dismiss()
      return
    }

    var delta = action === "prev" ? -1 : 1
    if (!root.opened) root.beginOpen(delta)
    else root.cycle(delta)
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "920four.app-switcher")
  }

  function isSuperKey(key) {
    return key === Qt.Key_Meta || key === Qt.Key_Super_L || key === Qt.Key_Super_R
  }

  ListModel { id: appModel }

  Timer {
    id: ignoreTimer
    interval: 80
    onTriggered: root.ignoreTab = false
  }

  // Overlay uses exclusive keyboard grab. Hyprland cannot focus another
  // window until that grab is gone, so switch after dismiss.
  Timer {
    id: switchTimer
    interval: 80
    onTriggered: root.dispatchFocus(root.pendingAddress, root.pendingClass, root.pendingWorkspace, root.pendingMonitor)
  }

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-app-switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: Color.menu.scrim
      opacity: 0.18
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: root.opened
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        if (!root.opened) return
        if (event.key === Qt.Key_Escape) {
          root.dismiss()
          event.accepted = true
        } else if (event.key === Qt.Key_Tab) {
          if (!root.ignoreTab)
            root.cycle(event.modifiers & Qt.ShiftModifier ? -1 : 1)
          event.accepted = true
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
          root.cycle(-1)
          event.accepted = true
        } else if (event.key === Qt.Key_Right) {
          root.cycle(1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
          root.commitSwitch()
          event.accepted = true
        }
      }
      Keys.onReleased: function(event) {
        if (!root.opened) return
        if (root.isSuperKey(event.key)) {
          root.commitSwitch()
          event.accepted = true
        }
      }
    }

    BorderSurface {
      id: card
      width: Math.min(panel.width - Style.gapsOut * 2, Math.max(Style.space(160), appRow.width + root.pad * 2))
      height: root.cellSize + root.pad * 2
      radius: Style.cornerRadius + Style.space(10)
      // Light grey glass, with an edge that is bright at the top and fades down.
      color: Qt.rgba(0.85, 0.85, 0.87, 0.65)
      borderSpec: ({
        color: Qt.rgba(1, 1, 1, 0.9),
        widths: Border.flat("white", Math.max(1, Style.space(1.5))).widths,
        gradient: { colors: [Qt.rgba(1, 1, 1, 0.95), Qt.rgba(1, 1, 1, 0.15)], angle: 90, enabled: true }
      })
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.verticalCenter: parent.verticalCenter

      MouseArea {
        anchors.fill: parent
        onClicked: {}
      }

      Row {
        id: appRow
        anchors.centerIn: parent
        spacing: Style.space(6)

        Repeater {
          model: appModel
          delegate: Item {
            id: cell
            required property int index
            required property string name
            required property string icon
            readonly property bool selected: index === root.selectedIndex

            width: root.cellSize
            height: root.cellSize

            Rectangle {
              anchors.centerIn: parent
              width: root.iconSize + Style.space(12)
              height: root.iconSize + Style.space(12)
              radius: Style.cornerRadius
              color: cell.selected ? Qt.rgba(0, 0, 0, 0.22) : "transparent"

              Image {
                anchors.centerIn: parent
                width: root.iconSize
                height: root.iconSize
                source: cell.icon
                fillMode: Image.PreserveAspectFit
                smooth: true
                layer.enabled: true
                layer.effect: MultiEffect {
                  shadowEnabled: true
                  shadowColor: "black"
                  shadowOpacity: 0.7
                  shadowBlur: 0.7
                  shadowVerticalOffset: Style.space(4)
                }
              }
            }

            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.bottom: parent.bottom
              width: Style.space(22)
              height: Style.space(3)
              radius: height / 2
              color: Qt.rgba(0, 0, 0, 0.6)
              opacity: cell.selected ? 1 : 0
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: function() {
                if (root.pointerMoved) root.selectedIndex = cell.index
              }
              onPositionChanged: function(mouse) {
                var p = mapToItem(null, mouse.x, mouse.y)
                if (root.pointerMovedTo(p.x, p.y)) root.selectedIndex = cell.index
              }
              onClicked: {
                root.selectedIndex = cell.index
                root.commitSwitch()
              }
            }
          }
        }
      }
    }
  }
}
