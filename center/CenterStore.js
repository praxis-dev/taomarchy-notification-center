// The notification center's list and its mutes, with no QML in it so
// `node --test` can run it. Times are seconds since 1970, as the daemon's are.
//
// An entry is what the daemon stores of a notification (Store.persistable)
// plus: workspace (of the sender's window when it arrived, 0 when it had
// none), read, and reason (why the card left: expired, dismissed, activated,
// silenced, fullscreen, muted).
//
// Mutes: { all, apps: { <source>: until }, workspaces: { <id>: until } }.
// `until` is a time, FOREVER, or 0 for none.

var FOREVER = -1
var LIMIT = 500
var KEEP_DAYS = [1, 7, 30]
var CHOICES = ["hour", "hours8", "tomorrow", "forever"]
var KEY = /^[A-Za-z0-9_-]{1,120}$/

function emptyMutes() { return { all: 0, apps: {}, workspaces: {} } }

function keepDays(value) {
  var days = Number(value)
  return KEEP_DAYS.indexOf(days) >= 0 ? days : 7
}

// ---------------------------------------------------------------- entries

// The name a notification's sender goes by in the list and in the mutes: the
// site for a browser, else the app.
function sourceName(row) {
  return String((row && (row.source || row.app)) || "").trim()
}

function sourceKey(row) { return sourceName(row).toLowerCase() }

function workspaceId(value) {
  var id = Number(value)
  return isFinite(id) && id > 0 && id < 1000 ? Math.floor(id) : 0
}

// `stored` has been through the daemon's own sanitiser already.
function entryFrom(stored, extra) {
  if (!stored || typeof stored.key !== "string" || !KEY.test(stored.key)) return null
  var out = {}
  for (var k in stored) out[k] = stored[k]
  extra = extra || {}
  out.workspace = workspaceId(extra.workspace)
  out.read = extra.read === true
  out.reason = /^[a-z]{1,32}$/.test(String(extra.reason || "")) ? String(extra.reason) : ""
  out.ts = typeof out.ts === "number" && isFinite(out.ts) && out.ts > 0 ? out.ts : 0
  return out
}

function find(entries, key) {
  for (var i = 0; i < entries.length; i++) if (entries[i].key === key) return entries[i]
  return null
}

// Newest first. A second entry under the same key takes the first one's place.
function upsert(entries, entry) {
  if (!entry) return entries
  var out = entries.filter(function(e) { return e.key !== entry.key })
  var at = 0
  while (at < out.length && out[at].ts > entry.ts) at++
  out.splice(at, 0, entry)
  return out
}

function remove(entries, key) {
  return entries.filter(function(e) { return e.key !== key })
}

// Every entry, or only those of `keys`.
function markRead(entries, keys) {
  var changed = false
  var out = entries.map(function(e) {
    if (e.read || (keys && keys.indexOf(e.key) < 0)) return e
    changed = true
    var copy = {}
    for (var k in e) copy[k] = e[k]
    copy.read = true
    return copy
  })
  return changed ? out : entries
}

// The recent past only: whichever of the days and the count bites first.
function retain(entries, now, days) {
  var cutoff = now - keepDays(days) * 86400
  var out = []
  for (var i = 0; i < entries.length && out.length < LIMIT; i++)
    if (entries[i].ts > cutoff) out.push(entries[i])
  return out.length === entries.length ? entries : out
}

function unread(entries) {
  var n = 0
  for (var i = 0; i < entries.length; i++) if (!entries[i].read) n++
  return n
}

// One that would have stayed on screen until answered is still waiting.
function waiting(entries) {
  for (var i = 0; i < entries.length; i++)
    if (!entries[i].read && (entries[i].sticky === true || Number(entries[i].urgency) === 2)) return true
  return false
}

// ------------------------------------------------------------------- days

function dayKey(ms) {
  var d = new Date(ms)
  return d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate()
}

// The list as the panel draws it: a "day" item, then that day's entries,
// newest day first. `limit` cuts the entries, and `more` says how many it cut.
function items(entries, nowMs, limit) {
  var today = dayKey(nowMs)
  var y = new Date(nowMs)
  y.setDate(y.getDate() - 1)
  var yesterday = dayKey(y.getTime())
  var out = [], last = 0, shown = 0
  for (var i = 0; i < entries.length; i++) {
    if (limit > 0 && shown >= limit) break
    var day = dayKey(entries[i].ts * 1000)
    if (day !== last) {
      out.push({ type: "day", day: day, ts: entries[i].ts,
                 kind: day === today ? "today" : day === yesterday ? "yesterday" : "date" })
      last = day
    }
    out.push({ type: "entry", entry: entries[i] })
    shown++
  }
  return { items: out, more: entries.length - shown }
}

// ------------------------------------------------------------------ mutes

function active(until, now) {
  return until === FOREVER || (typeof until === "number" && until > now)
}

// When a choice of the panel ends: in an hour, in eight, at eight tomorrow
// morning, or never.
function untilFor(choice, nowMs) {
  var now = Math.floor(nowMs / 1000)
  if (choice === "hour") return now + 3600
  if (choice === "hours8") return now + 8 * 3600
  if (choice === "tomorrow") {
    var d = new Date(nowMs)
    d.setDate(d.getDate() + 1)
    d.setHours(8, 0, 0, 0)
    return Math.floor(d.getTime() / 1000)
  }
  if (choice === "forever") return FOREVER
  // A number of minutes, for scripts and tests.
  var minutes = Number(choice)
  return isFinite(minutes) && minutes > 0 ? now + Math.round(minutes * 60) : 0
}

function copyMutes(mutes) {
  var out = emptyMutes()
  out.all = mutes.all
  for (var a in mutes.apps) out.apps[a] = mutes.apps[a]
  for (var w in mutes.workspaces) out.workspaces[w] = mutes.workspaces[w]
  return out
}

// kind: "all", "app" or "workspace". until 0 lifts the mute.
function setMute(mutes, kind, name, until) {
  var out = copyMutes(mutes)
  if (kind === "all") out.all = until
  else if (kind === "app" || kind === "workspace") {
    var map = kind === "app" ? out.apps : out.workspaces
    var key = kind === "app" ? String(name || "").trim().toLowerCase() : String(workspaceId(name))
    if (!key || key === "0") return mutes
    if (until) map[key] = until
    else delete map[key]
  } else return mutes
  return out
}

function muteUntil(mutes, kind, name) {
  if (kind === "all") return mutes.all || 0
  if (kind === "app") return mutes.apps[String(name || "").trim().toLowerCase()] || 0
  return mutes.workspaces[String(workspaceId(name))] || 0
}

// The mutes still standing at `now`, and whether any ended.
function prune(mutes, now) {
  var out = emptyMutes(), ended = false
  if (active(mutes.all, now)) out.all = mutes.all
  else if (mutes.all) ended = true
  for (var a in mutes.apps) {
    if (active(mutes.apps[a], now)) out.apps[a] = mutes.apps[a]
    else ended = true
  }
  for (var w in mutes.workspaces) {
    if (active(mutes.workspaces[w], now)) out.workspaces[w] = mutes.workspaces[w]
    else ended = true
  }
  return { mutes: ended ? out : mutes, ended: ended }
}

// The first time a mute ends, 0 when none does.
function nextEnd(mutes, now) {
  var next = 0
  function see(until) { if (until > now && (!next || until < next)) next = until }
  see(mutes.all)
  for (var a in mutes.apps) see(mutes.apps[a])
  for (var w in mutes.workspaces) see(mutes.workspaces[w])
  return next
}

// "app", "workspace" or "": what keeps this sender's cards off the screen.
function muteReason(mutes, source, workspace, now) {
  if (active(mutes.apps[String(source || "").toLowerCase()], now)) return "app"
  var id = workspaceId(workspace)
  if (id && active(mutes.workspaces[String(id)], now)) return "workspace"
  return ""
}

// The senders the panel lists: everyone in the list, with the workspace last
// seen and a count, then anyone muted who is not in it. Most recent first.
function apps(entries, mutes, now) {
  var seen = {}, out = []
  for (var i = 0; i < entries.length; i++) {
    var key = sourceKey(entries[i])
    if (!key) continue
    if (!seen[key]) {
      seen[key] = { key: key, name: sourceName(entries[i]), sample: entries[i],
                    workspace: 0, count: 0, until: muteUntil(mutes, "app", key) }
      out.push(seen[key])
    }
    seen[key].count++
    if (!seen[key].workspace) seen[key].workspace = workspaceId(entries[i].workspace)
  }
  for (var muted in mutes.apps) {
    if (!seen[muted] && active(mutes.apps[muted], now))
      out.push({ key: muted, name: muted, sample: null, workspace: 0, count: 0, until: mutes.apps[muted] })
  }
  return out
}

// ------------------------------------------------------------ persistence

function validUntil(value) {
  return value === FOREVER || (typeof value === "number" && isFinite(value) && value > 0)
}

function parseSettings(text) {
  var out = { mutes: emptyMutes(), keepDays: 7 }
  var raw = String(text || "")
  if (!raw.trim() || raw.length > 262144) return out
  var read
  try { read = JSON.parse(raw) } catch (e) { return out }
  if (!read || typeof read !== "object" || Array.isArray(read)) return out
  out.keepDays = keepDays(read.keepDays)
  var m = read.mutes
  if (!m || typeof m !== "object") return out
  if (validUntil(m.all)) out.mutes.all = m.all
  var count = 0
  for (var a in (m.apps && typeof m.apps === "object" ? m.apps : {})) {
    if (count++ >= 200) break
    if (a.length <= 256 && validUntil(m.apps[a])) out.mutes.apps[a.toLowerCase()] = m.apps[a]
  }
  for (var w in (m.workspaces && typeof m.workspaces === "object" ? m.workspaces : {}))
    if (workspaceId(w) && validUntil(m.workspaces[w])) out.mutes.workspaces[String(workspaceId(w))] = m.workspaces[w]
  return out
}

function serialiseSettings(mutes, days) {
  return JSON.stringify({ keepDays: keepDays(days), mutes: mutes }) + "\n"
}

// The stored list, read defensively. `sanitise` is the daemon's own
// (Store.persistable), so a file another program wrote is held to its rules.
function parseEntries(text, sanitise) {
  var raw = String(text || "")
  if (!raw.trim() || raw.length > LIMIT * 4096 * 2) return []
  var value
  try { value = JSON.parse(raw) } catch (e) { return [] }
  if (!Array.isArray(value)) return []
  var out = [], seen = {}
  for (var i = 0; i < value.length && out.length < LIMIT; i++) {
    var item = value[i]
    if (!item || typeof item !== "object" || Array.isArray(item)) continue
    if (typeof item.key !== "string" || !KEY.test(item.key) || seen[item.key]) continue
    var entry = entryFrom(sanitise ? sanitise(item) : item, item)
    if (!entry || !entry.ts) continue
    seen[entry.key] = true
    out.push(entry)
  }
  out.sort(function(a, b) { return b.ts - a.ts })
  return out
}

function serialiseEntries(entries) { return JSON.stringify(entries) + "\n" }

if (typeof module !== "undefined") {
  module.exports = {
    FOREVER: FOREVER, LIMIT: LIMIT, KEEP_DAYS: KEEP_DAYS, CHOICES: CHOICES,
    emptyMutes: emptyMutes, keepDays: keepDays, sourceName: sourceName, sourceKey: sourceKey,
    entryFrom: entryFrom, find: find, upsert: upsert, remove: remove, markRead: markRead,
    retain: retain, unread: unread, waiting: waiting, dayKey: dayKey, items: items,
    active: active, untilFor: untilFor, setMute: setMute, muteUntil: muteUntil, prune: prune,
    nextEnd: nextEnd, muteReason: muteReason, apps: apps,
    parseSettings: parseSettings, serialiseSettings: serialiseSettings,
    parseEntries: parseEntries, serialiseEntries: serialiseEntries
  }
}
