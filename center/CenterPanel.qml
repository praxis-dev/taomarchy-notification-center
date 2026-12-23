import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "CenterStore.js" as CS
import "Markup.js" as Markup
import "Icons.js" as Icons

// The notification center in the bar: a bell with the number of notifications
// not yet looked at, and a panel that lists every notification by day, with
// mutes, delete and reply. Center.qml, inside the daemon, holds the list; this
// file only shows it.
Panel {
  id: root
  moduleName: "@ID@"
  ipcTarget: "@ID@"
  manageIpc: false

  ShellIpc {
    target: root.ipcTarget
    // Every bar has this panel; a command means the one on the screen in use.
    function open(): void { root.inUse().open() }
    function close(): void { root.inUse().close() }
    function toggle(): void { root.inUse().toggle() }
    // The panel on its settings: who notifies, from where, and the mutes.
    function settings(): void {
      var target = root.inUse()
      target.open()
      target.settingsOpen = true
    }
  }

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)

  readonly property string glyphBell: "\u{F009A}"
  readonly property string glyphBellOff: "\u{F009B}"
  readonly property string glyphBellOutline: "\u{F009C}"
  readonly property string glyphClose: "\u{F0156}"
  readonly property string glyphSend: "\u{F048A}"
  readonly property string glyphMore: "\u{F0140}"
  readonly property string glyphLess: "\u{F0143}"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string screenName: QsWindow.window && QsWindow.window.screen ? String(QsWindow.window.screen.name) : ""

  // The daemon's half, found by the beacon it leaves in the shell's registry
  // of command handlers (see Center.qml).
  readonly property var center: {
    var revision = IpcRegistry.revision
    var beacon = IpcRegistry.handlerFor("taomarchy.notification-center")
    return beacon ? beacon.owner : null
  }
  function inUse() { return (center && center.panelInUse()) || root }
  property var registeredWith: null
  onCenterChanged: {
    if (registeredWith === center) return
    registeredWith = center
    if (center) center.addPanel(root)
  }
  Component.onCompleted: if (center && registeredWith !== center) { registeredWith = center; center.addPanel(root) }
  Component.onDestruction: if (registeredWith) { try { registeredWith.removePanel(root) } catch (e) {} }

  readonly property var entries: center ? center.entries : []
  readonly property var mutes: center ? center.mutes : CS.emptyMutes()
  readonly property int unread: center ? center.unread : 0
  readonly property bool allMuted: center ? center.allMuted : false
  readonly property string replyKey: center ? center.replyKey : ""

  // What has been typed into the reply field. Kept here and not in the field:
  // a notification that arrives moves every row down one, and the field of
  // the entry being answered is then another field.
  property string replyDraft: ""
  onReplyKeyChanged: replyDraft = ""

  // The entries shown whole, by key: a click on the arrow that hovering shows.
  property var expanded: ({})
  function toggleExpanded(key) {
    var next = {}
    for (var k in expanded) next[k] = true
    if (next[key]) delete next[key]
    else next[key] = true
    expanded = next
  }

  property bool settingsOpen: false
  // What has its "for how long" choices open: "all", "app:<name>" or "workspace:<id>".
  property string choosing: ""
  property int shown: 60
  property double nowMs: Date.now()
  readonly property var listing: CS.items(entries, nowMs, shown)

  readonly property Item panelFlick: panel.loadedContent ? panel.loadedContent.panelFlick : null

  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  onOpenedChanged: {
    nowMs = Date.now()
    if (opened) {
      settingsOpen = false
      choosing = ""
      expanded = ({})
      shown = 60
      if (panelFlick) panelFlick.contentY = 0
      Qt.callLater(function() { if (panel.loadedContent && root.replyKey === "") panel.loadedContent.forceActiveFocus() })
    } else if (center) {
      // Looked at: nothing in the list is new any more.
      center.markRead(null)
      center.replyKey = ""
    }
  }

  function untilText(until) {
    if (until === CS.FOREVER) return strings.t("muted.forever")
    var date = new Date(until * 1000)
    var sameDay = CS.dayKey(until * 1000) === CS.dayKey(nowMs)
    return strings.t("muted.until").arg(sameDay ? date.toLocaleTimeString(locale, "HH:mm")
                                                : date.toLocaleString(locale, "ddd HH:mm"))
  }

  function timeText(ts) { return new Date(ts * 1000).toLocaleTimeString(locale, "HH:mm") }

  function dayText(item) {
    if (item.kind === "today") return strings.t("today")
    if (item.kind === "yesterday") return strings.t("yesterday")
    return new Date(item.ts * 1000).toLocaleDateString(locale, "dddd d MMMM")
  }

  readonly property string metaText: {
    if (allMuted) return untilText(mutes.all || CS.FOREVER)
    if (unread > 0) return strings.tn("new", unread).arg(Commons.I18n.formatNumber(unread))
    return entries.length > 0 ? strings.t("nothingNew") : strings.t("empty")
  }

  function iconFor(row) {
    if (!row) return ""
    var want = Icons.candidates(row)
    for (var i = 0; i < want.themed.length; i++) {
      var found = Quickshell.iconPath(want.themed[i], true)
      if (found) return found
    }
    // Else by the app's launcher entry, which names its icon.
    for (var j = 0; j < want.entries.length; j++) {
      var entry = want.entries[j] ? DesktopEntries.heuristicLookup(want.entries[j]) : null
      var named = entry && entry.icon ? Quickshell.iconPath(entry.icon, true) : ""
      if (named) return named
    }
    return ""
  }

  function choose(what) { choosing = choosing === what ? "" : what }

  function mute(kind, name, choice) {
    if (center) center.setMute(kind, name, choice)
    choosing = ""
  }

  function openEntry(key) {
    if (!center) return
    center.open(key)
    root.close()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.allMuted ? root.glyphBellOff : (root.unread > 0 ? root.glyphBell : root.glyphBellOutline)
    labelText: root.unread > 0 ? Commons.I18n.formatNumber(root.unread) : ""
    active: root.center ? root.center.waiting : false
    tooltipText: strings.t("title")
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton && root.center) {
        if (root.allMuted) root.center.unmute("all", "")
        else root.center.setMute("all", "", "forever")
      } else root.toggle()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(520))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(900))

    content: PanelKeyCatcher {
      property alias panelFlick: panelFlick
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { id: scroll; policy: ScrollBar.AsNeeded }

        Column {
          id: column
          // Leave the scrollbar its own strip, so it never lies over the text.
          width: panelFlick.width - (panelFlick.interactive ? scroll.width + Style.space(8) : 0)
          spacing: Style.space(12)

          Item {
            id: header
            width: parent.width
            implicitHeight: hero.implicitHeight
            // The hero's trailingControl resolves `root` to PanelHero, so it
            // reaches panel state through this item instead.
            readonly property bool settingsOpen: root.settingsOpen
            readonly property string settingsLabel: root.settingsOpen ? strings.t("back") : strings.t("settings")
            function toggleSettings() { root.settingsOpen = !root.settingsOpen; root.choosing = "" }

            PanelHero {
              id: hero
              width: parent.width
              title: strings.t("title")
              meta: root.metaText
              foreground: root.foreground
              fontFamily: root.fontFamily
              iconOpacity: root.entries.length > 0 ? 1.0 : 0.5
              iconComponent: Component {
                Text {
                  textFormat: Text.PlainText
                  text: root.allMuted ? root.glyphBellOff : root.glyphBell
                  color: hero.foreground
                  font.family: hero.fontFamily
                  font.pixelSize: Style.font.display
                }
              }

              trailingControl: Component {
                Button {
                  text: header.settingsLabel
                  bordered: true
                  active: header.settingsOpen
                  foreground: hero.foreground
                  fontFamily: hero.fontFamily
                  onClicked: header.toggleSettings()
                }
              }
            }
          }

          // Mute all, and delete all.
          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            MuteControl {
              what: "all"
              label: strings.t("muteAll")
              until: root.allMuted ? (root.mutes.all || CS.FOREVER) : 0
              onLifted: if (root.center) root.center.unmute("all", "")
            }

            Item { Layout.fillWidth: true }

            Button {
              visible: root.entries.length > 0 && !root.settingsOpen
              text: strings.t("deleteAll")
              fontSize: Style.font.bodySmall
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: if (root.center) root.center.removeAll()
            }
          }

          Choices {
            width: parent.width
            what: "all"
            onChosen: function(choice) { root.mute("all", "", choice) }
          }

          PanelSeparator { foreground: root.foreground }

          // ---- the list, by day
          Column {
            visible: !root.settingsOpen
            width: parent.width
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              visible: root.entries.length === 0
              width: parent.width
              text: strings.t("empty.detail")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.WordWrap
            }

            Repeater {
              model: root.listing.items.length

              Loader {
                id: slot
                required property int index
                readonly property var item: root.listing.items[index] || ({ type: "" })
                width: column.width
                sourceComponent: item.type === "day" ? dayHeader : item.type === "entry" ? entryRow : null

                Component {
                  id: dayHeader
                  PanelSectionHeader {
                    text: root.dayText(slot.item)
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                  }
                }

                Component {
                  id: entryRow
                  EntryRow { entry: slot.item.entry || ({}) }
                }
              }
            }

            Button {
              visible: root.listing.more > 0
              text: strings.t("older").arg(Commons.I18n.formatNumber(root.listing.more))
              fontSize: Style.font.bodySmall
              foreground: root.dim
              fontFamily: root.fontFamily
              onClicked: root.shown += 100
            }
          }

          // ---- settings: who sends, from where, and what is muted
          Column {
            visible: root.settingsOpen
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: strings.t("apps.title")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Text {
              textFormat: Text.PlainText
              visible: appRows.count === 0
              width: parent.width
              text: strings.t("apps.none")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            Repeater {
              id: appRows
              model: root.settingsOpen ? CS.apps(root.entries, root.mutes, root.nowMs / 1000) : []

              Column {
                id: appRow
                required property var modelData
                width: column.width
                spacing: Style.space(4)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(10)

                  AppIcon {
                    source: root.iconFor(appRow.modelData.sample)
                    name: appRow.modelData.name
                  }

                  ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(1)

                    Text {
                      textFormat: Text.PlainText
                      Layout.fillWidth: true
                      text: appRow.modelData.name
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      elide: Text.ElideRight
                    }

                    Text {
                      textFormat: Text.PlainText
                      Layout.fillWidth: true
                      text: {
                        var count = strings.tn("apps.count", appRow.modelData.count).arg(Commons.I18n.formatNumber(appRow.modelData.count))
                        return appRow.modelData.workspace > 0
                          ? strings.t("apps.onWorkspace").arg(count).arg(appRow.modelData.workspace) : count
                      }
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }

                  MuteControl {
                    what: "app:" + appRow.modelData.key
                    label: strings.t("mute")
                    until: CS.active(appRow.modelData.until, root.nowMs / 1000) ? appRow.modelData.until : 0
                    onLifted: if (root.center) root.center.unmute("app", appRow.modelData.key)
                  }
                }

                Choices {
                  width: parent.width
                  what: "app:" + appRow.modelData.key
                  onChosen: function(choice) { root.mute("app", appRow.modelData.key, choice) }
                }
              }
            }

            PanelSeparator { foreground: root.foreground }

            PanelSectionHeader {
              text: strings.t("workspaces.title")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.settingsOpen ? 10 : 0

              Column {
                id: workspaceRow
                required property int index
                readonly property int workspace: index + 1
                readonly property double until: root.mutes.workspaces[String(workspace)] || 0
                width: column.width
                spacing: Style.space(4)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(10)

                  Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: strings.t("workspace").arg(workspaceRow.workspace)
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                  }

                  MuteControl {
                    what: "workspace:" + workspaceRow.workspace
                    label: strings.t("mute")
                    until: CS.active(workspaceRow.until, root.nowMs / 1000) ? workspaceRow.until : 0
                    onLifted: if (root.center) root.center.unmute("workspace", workspaceRow.workspace)
                  }
                }

                Choices {
                  width: parent.width
                  what: "workspace:" + workspaceRow.workspace
                  onChosen: function(choice) { root.mute("workspace", workspaceRow.workspace, choice) }
                }
              }
            }

            PanelSeparator { foreground: root.foreground }

            PanelSectionHeader {
              text: strings.t("keep.title")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Row {
              spacing: Style.space(6)

              Repeater {
                model: CS.KEEP_DAYS

                Button {
                  required property int modelData
                  text: strings.tn("keep.days", modelData).arg(Commons.I18n.formatNumber(modelData))
                  fontSize: Style.font.bodySmall
                  bordered: true
                  active: root.center ? root.center.keepDays === modelData : false
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: if (root.center) root.center.setKeepDays(modelData)
                }
              }
            }
          }
        }
      }
    }
  }

  // "Mute", or once muted, until when and a way back. The choice of how long
  // opens in a Choices under the same name.
  component MuteControl: Row {
    id: control
    property string what: ""
    property string label: ""
    // 0 while not muted.
    property double until: 0
    signal lifted()

    spacing: Style.space(8)

    Button {
      visible: control.until === 0
      text: control.label
      fontSize: Style.font.bodySmall
      bordered: true
      active: root.choosing === control.what
      foreground: root.foreground
      fontFamily: root.fontFamily
      onClicked: root.choose(control.what)
    }

    Text {
      textFormat: Text.PlainText
      visible: control.until !== 0
      anchors.verticalCenter: parent.verticalCenter
      text: control.until !== 0 ? root.untilText(control.until) : ""
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Button {
      visible: control.until !== 0
      text: strings.t("unmute")
      fontSize: Style.font.bodySmall
      bordered: true
      foreground: root.foreground
      fontFamily: root.fontFamily
      onClicked: control.lifted()
    }
  }

  // For how long, while `what` is being muted.
  component Choices: Flow {
    id: choices
    property string what: ""
    signal chosen(string choice)

    visible: root.choosing === what
    spacing: Style.space(6)

    Repeater {
      model: choices.visible ? CS.CHOICES : []

      Button {
        required property string modelData
        text: strings.t("for." + modelData)
        fontSize: Style.font.bodySmall
        bordered: true
        foreground: root.foreground
        fontFamily: root.fontFamily
        onClicked: choices.chosen(modelData)
      }
    }
  }

  // An app's icon, or its initial when the theme has none for it.
  component AppIcon: Item {
    id: appIcon
    property string source: ""
    property string name: ""
    implicitWidth: Style.space(28)
    implicitHeight: Style.space(28)
    Layout.alignment: Qt.AlignTop

    Image {
      anchors.fill: parent
      visible: appIcon.source !== ""
      source: appIcon.source
      sourceSize.width: Math.round(width * 2)
      sourceSize.height: Math.round(height * 2)
      fillMode: Image.PreserveAspectFit
      asynchronous: true
    }

    Rectangle {
      anchors.fill: parent
      visible: appIcon.source === ""
      radius: Style.cornerRadius
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.1)

      Text {
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: appIcon.name ? appIcon.name.charAt(0).toUpperCase() : root.glyphBell
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }
    }
  }

  // One notification: who and where and when, what it says, and what can be
  // done with it.
  component EntryRow: Item {
    id: row
    property var entry: ({})
    readonly property string key: String(entry.key || "")
    readonly property string source: CS.sourceName(entry)
    readonly property int revision: root.center ? root.center.refsRevision : 0
    readonly property var actions: root.center ? root.center.actionsOf(key, revision) : []
    readonly property bool canReply: root.center ? root.center.hasReply(key, revision) : false
    readonly property bool replying: canReply && root.replyKey === key
    readonly property double appUntil: root.mutes.apps[CS.sourceKey(entry)] || 0
    readonly property string bodyLine: Markup.oneLine(entry.body || "")
    readonly property bool whole: root.expanded[key] === true
    // Cut short now, or shown whole and able to fold back.
    readonly property bool expandable: whole || summaryText.truncated || bodyText.truncated

    implicitHeight: content.implicitHeight + Style.space(14)

    function takeKeyboard() {
      replyField.text = root.replyDraft
      Qt.callLater(function() { replyField.forceActiveFocus() })
    }
    onReplyingChanged: if (replying) takeKeyboard()
    Component.onCompleted: if (replying) takeKeyboard()

    Rectangle {
      anchors.fill: parent
      visible: hover.hovered
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.07)
    }

    HoverHandler { id: hover }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openEntry(row.key)
    }

    // Over the time, and outside the layout: a row is as tall under the
    // pointer as it is without it.
    Row {
      z: 2
      visible: hover.hovered
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.top: parent.top
      anchors.topMargin: Style.space(3)
      spacing: Style.space(2)

      Button {
        visible: row.expandable
        text: row.whole ? root.glyphLess : root.glyphMore
        tooltipText: row.whole ? strings.t("collapse") : strings.t("expand")
        fontSize: Style.font.caption
        verticalPadding: Style.space(2)
        foreground: root.dim
        fontFamily: root.fontFamily
        onClicked: root.toggleExpanded(row.key)
      }

      Button {
        visible: row.source !== "" && row.appUntil === 0
        text: strings.t("muteApp")
        fontSize: Style.font.caption
        verticalPadding: Style.space(2)
        foreground: root.dim
        fontFamily: root.fontFamily
        onClicked: root.choose("entry:" + row.key)
      }

      Button {
        text: root.glyphClose
        tooltipText: strings.t("delete")
        fontSize: Style.font.caption
        verticalPadding: Style.space(2)
        foreground: root.dim
        fontFamily: root.fontFamily
        onClicked: if (root.center) root.center.remove(row.key)
      }
    }

    RowLayout {
      id: content
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(7)
      spacing: Style.space(10)

      AppIcon {
        source: root.iconFor(row.entry)
        name: row.source
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(2)

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(8)

          Rectangle {
            visible: row.entry.read !== true
            implicitWidth: Style.space(7)
            implicitHeight: Style.space(7)
            radius: width / 2
            color: row.entry.sticky === true || Number(row.entry.urgency) === 2 ? root.urgent : Commons.Color.accent
          }

          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: row.entry.workspace > 0
              ? strings.t("entry.from").arg(row.source).arg(row.entry.workspace) : row.source
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          // Keeps its place under the pointer, so the row does not change
          // size when the buttons below take its spot.
          Text {
            id: timeLabel
            textFormat: Text.PlainText
            opacity: hover.hovered ? 0 : 1
            text: root.timeText(row.entry.ts || 0)
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          id: summaryText
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: text !== ""
          text: String(row.entry.summary || "")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: row.entry.read !== true
          elide: Text.ElideRight
          maximumLineCount: row.whole ? 20 : 2
          wrapMode: Text.Wrap
        }

        Text {
          id: bodyText
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: text !== ""
          text: row.bodyLine
          color: row.entry.read === true ? root.dim : root.foreground
          opacity: row.entry.read === true ? 1 : 0.85
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
          maximumLineCount: row.whole ? 200 : 2
          wrapMode: Text.Wrap
        }

        // For how long, when "Mute app" was pressed on this entry.
        Choices {
          Layout.fillWidth: true
          what: "entry:" + row.key
          onChosen: function(choice) { root.mute("app", CS.sourceKey(row.entry), choice) }
        }

        // The sender's own buttons, while the sender is still there.
        Flow {
          Layout.fillWidth: true
          visible: row.actions.length > 0 || (row.canReply && !row.replying)
          spacing: Style.space(6)

          Button {
            visible: row.canReply && !row.replying
            text: strings.t("reply")
            fontSize: Style.font.bodySmall
            bordered: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: if (root.center) root.center.replyKey = row.key
          }

          Repeater {
            model: row.actions

            Button {
              required property var modelData
              text: String(modelData.text || "")
              fontSize: Style.font.bodySmall
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: if (root.center) root.center.invoke(row.key, String(modelData.id))
            }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          visible: row.replying
          spacing: Style.space(6)

          TextField {
            id: replyField
            Layout.fillWidth: true
            placeholderText: (root.center && root.center.replyPlaceholder(row.key, row.revision)) || strings.t("reply.placeholder")
            foreground: root.foreground
            onTextEdited: root.replyDraft = text
            function send() {
              if (root.center && root.center.reply(row.key, text)) {
                text = ""
                root.replyDraft = ""
                root.close()
              }
            }
            Keys.onReturnPressed: send()
            Keys.onEnterPressed: send()
            Keys.onEscapePressed: {
              text = ""
              if (root.center) root.center.replyKey = ""
              if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
            }
          }

          Button {
            text: root.glyphSend
            tooltipText: strings.t("send")
            bordered: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: replyField.send()
          }
        }
      }
    }
  }
}
