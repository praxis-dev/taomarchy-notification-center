// The notification center: where a card goes when it leaves the screen.
//
// The daemon (Service.qml, Omarchy's own with a few lines changed by
// patch.py) hands every card that closes to take(), and every notification
// that quiet or a mute kept off the screen to takeQuiet(). A card that ran
// out of time keeps its sender's object here, still tracked, so the sender
// is not told it closed and its buttons and reply field go on working from
// the panel.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons

import "CenterStore.js" as CS
import "Store.js" as Store
import "Security.js" as Security
import "Markup.js" as Markup
import "Delivery.js" as Delivery

Item {
  id: center

  property var service: null

  // Every card shows this long, also one that used to wait for an answer.
  readonly property int cardDuration: 5000

  // Newest first; see CenterStore.js for what an entry holds.
  property var entries: []
  // key -> the sender's live Notification, for the entries that have one.
  property var refs: ({})
  property int refsRevision: 0
  readonly property int maxRefs: 100
  // Cards whose sender took them back while they were still on screen.
  property var withdrawn: ({})

  property var mutes: CS.emptyMutes()
  property int keepDays: 7

  readonly property int unread: CS.unread(entries)
  readonly property bool waiting: CS.waiting(entries)
  readonly property bool allMuted: service ? service.doNotDisturb === true : false

  // The entry whose reply field the panel should put the keyboard in.
  property string replyKey: ""

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  readonly property string replyLabel: strings.t("reply")

  function nowSeconds() { return Date.now() / 1000 }

  // ------------------------------------------------------------- arrival

  function windowOf(row) {
    if (!service || !row) return null
    return service.windowForPid(row.senderPid) || service.windowForSource(row.source)
      || service.windowForSource(row.app)
  }

  function workspaceOf(row) {
    var win = windowOf(row)
    return win ? CS.workspaceId(win.workspace) : 0
  }

  // "muted" when the sender's app or workspace is muted. What gets through Do
  // Not Disturb gets through this too.
  function muteReason(row) {
    if (Delivery.bypassesQuiet(row) || String((row && row.code) || "")) return ""
    var app = CS.sourceKey(row)
    var now = nowSeconds()
    if (CS.active(mutes.apps[app], now)) return "muted"
    // The window is looked up only when a workspace is muted at all.
    for (var w in mutes.workspaces)
      return CS.muteReason(mutes, app, workspaceOf(row), now) ? "muted" : ""
    return ""
  }

  // ------------------------------------------------------------- the shelf

  function put(row, extra) {
    if (!row || row.transient === true) return false
    var key = String(row.key || "")
    if (!key || key.indexOf("placeholder") === 0) return false
    var entry = CS.entryFrom(Store.persistable(row, 4096), extra)
    if (!entry) return false
    if (!entry.ts) entry.ts = nowSeconds()
    entries = CS.retain(CS.upsert(entries, entry), nowSeconds(), keepDays)
    saveSoon("entries")
    return !!CS.find(entries, key)
  }

  // A card closed: `row` is what it showed, null when it never got that far.
  function take(key, reason, row) {
    if (!service) return
    if (withdrawn[key]) {
      delete withdrawn[key]
      return
    }
    // Its sender took it back before it was shown.
    if (reason === "closed") return
    var shown = row || Store.liveEntry(service.liveEntries, key)
    if (!shown) return
    var expired = reason === "expired"
    if (!put(shown, { workspace: workspaceOf(shown), read: !expired, reason: reason })) return
    if (expired) adopt(key)
  }

  // Quiet or a mute kept it off the screen.
  function takeQuiet(key, row, reason) {
    if (put(row, { workspace: workspaceOf(row), read: false, reason: reason })) adopt(key)
  }

  // Takes the sender's object from the daemon, so the daemon's own release
  // finds nothing to close.
  function adopt(key) {
    var ref = service.refs[key]
    if (!ref) return
    delete service.refs[key]
    service.refsRevision += 1
    if (refs[key] && refs[key] !== ref) drop(key)
    refs[key] = ref
    refsRevision += 1
    watch(ref, key)
    var keys = Object.keys(refs)
    // The oldest go first: keys count up with time.
    if (keys.length > maxRefs) {
      keys.sort()
      for (var i = 0; i < keys.length - maxRefs; i++) drop(keys[i])
    }
  }

  function watch(ref, key) {
    ref.closed.connect(function() {
      if (center.refs[key] !== ref) return
      delete center.refs[key]
      center.refsRevision += 1
      center.forget(key)
    })
    // The sender wrote new words into it (replaces_id): that is a new
    // notification, so it goes back to the daemon and shows again.
    var queued = false
    var again = function() {
      queued = false
      if (center.refs[key] !== ref) return
      delete center.refs[key]
      center.refsRevision += 1
      center.forget(key)
      center.service.handleNotification(ref)
    }
    var schedule = function() {
      if (queued || center.refs[key] !== ref) return
      queued = true
      Qt.callLater(again)
    }
    ref.summaryChanged.connect(schedule)
    ref.bodyChanged.connect(schedule)
    ref.actionsChanged.connect(schedule)
  }

  // Lets go of the sender's object; the sender hears that it closed.
  function drop(key) {
    var ref = refs[key]
    if (!ref) return
    delete refs[key]
    refsRevision += 1
    try { ref.dismiss() } catch (e) {}
  }

  function senderClosed(key) {
    if (service && service.liveKeys[key]) withdrawn[key] = true
  }

  function forget(key) {
    if (!CS.find(entries, key)) return
    entries = CS.remove(entries, key)
    if (replyKey === key) replyKey = ""
    saveSoon("entries")
  }

  // ------------------------------------------------------------- the panel

  function remove(key) {
    drop(key)
    forget(key)
  }

  // Omarchy's first-run notifications are taken away by their summary once
  // their action has been done.
  function removeBySummary(summary) {
    var needle = String(summary || "")
    if (!needle) return false
    var keys = entries.filter(function(e) { return String(e.summary || "").indexOf(needle) !== -1 })
      .map(function(e) { return e.key })
    for (var i = 0; i < keys.length; i++) remove(keys[i])
    return keys.length > 0
  }

  function removeAll() {
    var keys = Object.keys(refs)
    for (var i = 0; i < keys.length; i++) drop(keys[i])
    if (!entries.length) return
    entries = []
    replyKey = ""
    saveSoon("entries")
  }

  function markRead(keys) {
    var next = CS.markRead(entries, keys || null)
    if (next === entries) return
    entries = next
    saveSoon("entries")
  }

  function hasReply(key, revision) {
    var ref = refs[key]
    try { return !!ref && ref.hasInlineReply === true } catch (e) { return false }
  }

  function replyPlaceholder(key, revision) {
    var ref = refs[key]
    try { return ref ? Security.bounded(ref.inlineReplyPlaceholder, 80) : "" } catch (e) { return "" }
  }

  // The sender's buttons, without the reply one, which the panel draws as a field.
  function actionsOf(key, revision) {
    if (!service) return []
    return service.senderActions(refs[key]).filter(function(a) { return a.id !== "taomarchy-reply" })
  }

  function invoke(key, identifier) {
    var ref = refs[key]
    if (!ref || !ref.actions || typeof identifier !== "string") return false
    for (var i = 0; i < Math.min(ref.actions.length, Security.MAX_ACTIONS); i++) {
      if (String(ref.actions[i].identifier) !== identifier) continue
      try { ref.actions[i].invoke() } catch (e) { return false }
      var entry = CS.find(entries, key) || {}
      // The sender answers by raising its window; the daemon focuses it.
      service.raiseFor = { pid: Number(entry.senderPid || 0), source: String(entry.source || ""), app: String(entry.app || "") }
      service.raiseUntil = Date.now() + 3000
      markRead([key])
      return true
    }
    return false
  }

  function reply(key, text) {
    var ref = refs[key]
    var words = String(text || "").trim()
    if (!ref || !words || !hasReply(key)) return false
    try { ref.sendInlineReply(words) } catch (e) { return false }
    markRead([key])
    if (replyKey === key) replyKey = ""
    return true
  }

  // A click on an entry: Omarchy's own click command, else the sender's
  // default action and its window, else its site, else the workspace it was on.
  function open(key) {
    var entry = CS.find(entries, key)
    if (!entry || !service) return false
    markRead([key])
    var argv = Security.parseExecArgv(entry.execArgv)
    if (argv) {
      Util.execArgv(argv)
      return true
    }
    var win = windowOf(entry)
    var handled = invoke(key, "default")
    if (win) service.focusWindow(win)
    else if (handled) return true
    else if (Markup.hostname(entry.source)) Security.openExternalUrl("https://" + Markup.hostname(entry.source) + "/")
    else if (entry.workspace > 0) Hyprland.dispatch('hl.dsp.focus({ workspace = "' + CS.workspaceId(entry.workspace) + '" })')
    else if (String(entry.app || "")) Util.execArgv(["omarchy-hyprland-focus-app", String(entry.app)])
    else return false
    return true
  }

  // ---- the bar's panels
  //
  // Omarchy hands a bar widget no service, not even its own plugin's, and a
  // script the two halves both import is loaded once for each. What they do
  // share is the shell's registry of command handlers: the center leaves a
  // beacon there, under a name nothing calls, and each panel looks it up.
  QtObject {
    id: beacon
    readonly property bool enabled: true
    readonly property string target: "taomarchy.notification-center"
    readonly property var owner: center
  }

  property var panels: []

  function alive(panel) {
    try { return !!panel && typeof panel.open === "function" } catch (e) { return false }
  }

  function addPanel(panel) {
    var next = panels.filter(alive)
    if (next.indexOf(panel) < 0) next.push(panel)
    panels = next
  }

  function removePanel(panel) {
    panels = panels.filter(function(p) { return p !== panel && center.alive(p) })
  }

  // The panel on the bar of the screen in use, else the first one.
  function panelInUse() {
    var screenName = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name) : ""
    var live = panels.filter(alive)
    for (var i = 0; i < live.length; i++)
      if (live[i].screenName === screenName) return live[i]
    return live.length ? live[0] : null
  }

  function requestOpen() {
    var panel = panelInUse()
    if (!panel) return false
    panel.open()
    return true
  }

  // The card's Reply button: the card goes to the list and the panel opens
  // with the keyboard in its reply field.
  function replyFromCard(key) {
    replyKey = key
    service.closeToast(key, "expired", true)
    replyOpen.restart()
  }

  // After the card has gone: it is in the list only then.
  Timer {
    id: replyOpen
    interval: 60
    onTriggered: {
      if (!CS.find(center.entries, center.replyKey)) center.replyKey = ""
      else center.requestOpen()
    }
  }

  // ------------------------------------------------------------- mutes

  function setMute(kind, name, choice) {
    var until = CS.untilFor(choice, Date.now())
    if (!until) return false
    mutes = CS.setMute(mutes, kind, name, until)
    if (kind === "all" && service) service.setDoNotDisturb(true)
    saveSoon("settings")
    return true
  }

  function unmute(kind, name) {
    mutes = CS.setMute(mutes, kind, name, 0)
    if (kind === "all" && service) service.setDoNotDisturb(false)
    saveSoon("settings")
  }

  function setKeepDays(days) {
    keepDays = CS.keepDays(days)
    saveSoon("settings")
    tick()
  }

  // "Mute all" is the daemon's Do Not Disturb with an end, so the bar's
  // indicator, the key and the menu entry for it go on working.
  Connections {
    target: center.service
    function onDoNotDisturbChanged() {
      if (!center.settingsLoaded) return
      var on = center.service.doNotDisturb === true
      if (on === !!center.mutes.all) return
      center.mutes = CS.setMute(center.mutes, "all", "", on ? CS.FOREVER : 0)
      center.saveSoon("settings")
    }
  }

  function tick() {
    if (!settingsLoaded || !service || !service.quietLoaded) return
    var now = nowSeconds()
    var pruned = CS.prune(mutes, now)
    if (pruned.ended) {
      var allEnded = !!mutes.all && !pruned.mutes.all
      mutes = pruned.mutes
      if (allEnded) service.setDoNotDisturb(false)
      saveSoon("settings")
    }
    if (entriesLoaded) {
      var kept = CS.retain(entries, now, keepDays)
      if (kept !== entries) {
        var gone = entries.filter(function(e) { return kept.indexOf(e) < 0 })
        entries = kept
        for (var i = 0; i < gone.length; i++) drop(gone[i].key)
        saveSoon("entries")
      }
    }
  }

  // At the next mute's end, and at least every ten minutes for the old entries.
  Timer {
    interval: {
      var next = CS.nextEnd(center.mutes, center.nowSeconds())
      var wait = next ? (next - center.nowSeconds()) * 1000 + 500 : 600000
      return Math.max(1000, Math.min(600000, wait))
    }
    running: center.settingsLoaded
    repeat: true
    onTriggered: center.tick()
  }

  // ------------------------------------------------------------- store
  //
  // State, in ~/.local/state/omarchy/notification-center/: center.json (the
  // list) and settings.json (the mutes and how long the list keeps an entry).
  // Each is read once and rewritten whole a moment after it changes.
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/omarchy/notification-center"
  property bool storeReady: false
  property bool entriesLoaded: false
  property bool settingsLoaded: false
  property var unsaved: ({})

  function saveSoon(file) {
    unsaved[file] = true
    if (!saveTimer.running) saveTimer.start()
  }

  Timer {
    id: saveTimer
    interval: 250
    onTriggered: center.flush()
  }

  // A file is written only once it has been read, so a start never overwrites
  // what the last session left.
  function flush() {
    if (unsaved.entries && entriesLoaded) {
      delete unsaved.entries
      entriesFile.setText(CS.serialiseEntries(entries))
    }
    if (unsaved.settings && settingsLoaded) {
      delete unsaved.settings
      settingsFile.setText(CS.serialiseSettings(mutes, keepDays))
    }
  }

  function loadEntries(text) {
    if (entriesLoaded) return
    var stored = CS.parseEntries(text, function(item) { return Store.persistable(item, 4096) })
    // Anything that arrived while the file was being read is newer.
    var merged = stored
    for (var i = entries.length - 1; i >= 0; i--) merged = CS.upsert(merged, entries[i])
    entries = CS.retain(merged, nowSeconds(), keepDays)
    entriesLoaded = true
    if (unsaved.entries || CS.serialiseEntries(entries) !== String(text)) saveSoon("entries")
  }

  function loadSettings(text) {
    if (settingsLoaded) return
    var read = CS.parseSettings(text)
    var changed = !!unsaved.settings
    keepDays = read.keepDays
    // A mute set while the file was being read wins.
    var merged = read.mutes
    if (mutes.all) merged = CS.setMute(merged, "all", "", mutes.all)
    for (var a in mutes.apps) merged = CS.setMute(merged, "app", a, mutes.apps[a])
    for (var w in mutes.workspaces) merged = CS.setMute(merged, "workspace", w, mutes.workspaces[w])
    mutes = merged
    settingsLoaded = true
    if (changed) saveSoon("settings")
    tick()
  }

  FileView {
    id: entriesFile
    path: center.storeReady ? center.stateDir + "/center.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: center.loadEntries(text())
    onLoadFailed: center.loadEntries("")
  }

  FileView {
    id: settingsFile
    path: center.storeReady ? center.stateDir + "/settings.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: center.loadSettings(text())
    onLoadFailed: center.loadSettings("")
  }

  // The private folder and its files, at 0600; an atomic write keeps the mode
  // of the file it replaces.
  Process {
    id: storePrepare
    command: ["bash", "-c",
      "umask 077\n" +
      "dir=$1\n" +
      "mkdir -p -- \"$dir\" && chmod 700 -- \"$dir\" || exit 1\n" +
      "for name in center.json settings.json; do\n" +
      "  file=$dir/$name\n" +
      "  if [[ -L $file ]]; then rm -f -- \"$file\"; fi\n" +
      "  if [[ -f $file ]]; then chmod 600 -- \"$file\"; elif [[ ! -e $file ]]; then : >\"$file\"; fi\n" +
      "done\n",
      "notification-center-state", center.stateDir]
    onExited: function(code) { center.storeReady = code === 0 }
  }

  Component.onCompleted: {
    storePrepare.running = true
    IpcRegistry.register(beacon)
  }

  Component.onDestruction: {
    flush()
    IpcRegistry.unregister(beacon)
  }

  // ------------------------------------------------------------- for scripts

  function stateJson() {
    var now = nowSeconds()
    return JSON.stringify({
      unread: unread, waiting: waiting, allMuted: allMuted, keepDays: keepDays, mutes: mutes,
      entries: entries.map(function(e) {
        return { key: e.key, app: e.app, source: e.source, summary: e.summary, body: e.body,
                 workspace: e.workspace, read: e.read, reason: e.reason, age: Math.round(now - e.ts),
                 live: !!center.refs[e.key], reply: center.hasReply(e.key),
                 actions: center.actionsOf(e.key).map(function(a) { return a.id }) }
      })
    })
  }
}
