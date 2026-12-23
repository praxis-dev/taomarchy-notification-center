const assert = require("node:assert")
const test = require("node:test")
const S = require("../center/CenterStore.js")

// Noon on a fixed local day, so nothing here crosses midnight by accident.
const NOON_MS = new Date(2026, 5, 15, 12, 0, 0).getTime()
const NOON = NOON_MS / 1000
const HOUR = 3600
const DAY = 86400

function entry(key, ts, more) {
  return S.entryFrom(Object.assign({ key, app: "Chat", source: "Chat", summary: key, body: "", ts }, more), more)
}

test("an entry keeps what the daemon stored and adds its own fields", () => {
  const e = S.entryFrom({ key: "n1", app: "Chat", summary: "Hi", ts: NOON }, { workspace: 3, read: false, reason: "expired" })
  assert.deepStrictEqual([e.app, e.summary, e.workspace, e.read, e.reason], ["Chat", "Hi", 3, false, "expired"])
})

test("an entry without a usable key is no entry", () => {
  assert.strictEqual(S.entryFrom({ key: "../x", ts: NOON }, {}), null)
  assert.strictEqual(S.entryFrom(null, {}), null)
})

test("a workspace that is no number of a workspace is none", () => {
  for (const bad of [-1, 0, "special", NaN, 5000])
    assert.strictEqual(entry("n1", NOON, { workspace: bad }).workspace, 0)
  assert.strictEqual(entry("n1", NOON, { workspace: "4" }).workspace, 4)
})

test("the list is newest first, and a key appears once", () => {
  let list = []
  list = S.upsert(list, entry("a", NOON))
  list = S.upsert(list, entry("c", NOON + 20))
  list = S.upsert(list, entry("b", NOON + 10))
  assert.deepStrictEqual(list.map(e => e.key), ["c", "b", "a"])
  list = S.upsert(list, entry("a", NOON + 30, { summary: "again" }))
  assert.deepStrictEqual(list.map(e => e.key), ["a", "c", "b"])
})

test("old entries drop off by days and by count", () => {
  const list = [entry("new", NOON - HOUR), entry("week", NOON - 6 * DAY), entry("old", NOON - 8 * DAY)]
  assert.deepStrictEqual(S.retain(list, NOON, 7).map(e => e.key), ["new", "week"])
  assert.deepStrictEqual(S.retain(list, NOON, 1).map(e => e.key), ["new"])
  assert.strictEqual(S.retain(list, NOON, 30), list)
  const many = []
  for (let i = 0; i < S.LIMIT + 20; i++) many.push(entry("n" + i, NOON - i))
  assert.strictEqual(S.retain(many, NOON, 7).length, S.LIMIT)
})

test("a number of days the panel does not offer is seven", () => {
  assert.strictEqual(S.keepDays(3), 7)
  assert.strictEqual(S.keepDays("30"), 30)
  assert.strictEqual(S.keepDays(undefined), 7)
})

test("unread counts what was not looked at; marking read leaves the rest alone", () => {
  const list = [entry("a", NOON + 2), entry("b", NOON + 1, { read: true }), entry("c", NOON)]
  assert.strictEqual(S.unread(list), 2)
  const one = S.markRead(list, ["a"])
  assert.strictEqual(S.unread(one), 1)
  assert.strictEqual(list[0].read, false)
  assert.strictEqual(S.unread(S.markRead(list, null)), 0)
  assert.strictEqual(S.markRead(one, ["a"]), one)
})

test("only an unread sticky or critical one is waiting", () => {
  assert.strictEqual(S.waiting([entry("a", NOON)]), false)
  assert.strictEqual(S.waiting([entry("a", NOON, { sticky: true })]), true)
  assert.strictEqual(S.waiting([entry("a", NOON, { urgency: 2 })]), true)
  assert.strictEqual(S.waiting([entry("a", NOON, { urgency: 2, read: true })]), false)
})

test("the list is cut into days, newest first", () => {
  const list = [entry("t2", NOON), entry("t1", NOON - HOUR), entry("y", NOON - DAY), entry("o", NOON - 3 * DAY)]
  const { items, more } = S.items(list, NOON_MS, 0)
  assert.deepStrictEqual(items.map(i => i.type === "day" ? i.kind : i.entry.key),
    ["today", "t2", "t1", "yesterday", "y", "date", "o"])
  assert.strictEqual(more, 0)
})

test("a limit cuts the list and says how many it cut", () => {
  const list = [entry("a", NOON), entry("b", NOON - 1), entry("c", NOON - 2)]
  const { items, more } = S.items(list, NOON_MS, 2)
  assert.strictEqual(items.filter(i => i.type === "entry").length, 2)
  assert.strictEqual(more, 1)
})

test("a mute ends an hour, eight hours or a morning later, or never", () => {
  assert.strictEqual(S.untilFor("hour", NOON_MS), NOON + HOUR)
  assert.strictEqual(S.untilFor("hours8", NOON_MS), NOON + 8 * HOUR)
  assert.strictEqual(S.untilFor("tomorrow", NOON_MS), new Date(2026, 5, 16, 8, 0, 0).getTime() / 1000)
  assert.strictEqual(S.untilFor("forever", NOON_MS), S.FOREVER)
  assert.strictEqual(S.untilFor("5", NOON_MS), NOON + 300)
  assert.strictEqual(S.untilFor("soon", NOON_MS), 0)
})

test("an app is muted by its name in any case, a workspace by its number", () => {
  let m = S.setMute(S.emptyMutes(), "app", " Chat ", NOON + HOUR)
  m = S.setMute(m, "workspace", 3, S.FOREVER)
  assert.strictEqual(S.muteReason(m, "chat", 0, NOON), "app")
  assert.strictEqual(S.muteReason(m, "CHAT", 0, NOON), "app")
  assert.strictEqual(S.muteReason(m, "mail", 3, NOON), "workspace")
  assert.strictEqual(S.muteReason(m, "mail", 4, NOON), "")
  assert.strictEqual(S.muteReason(m, "chat", 0, NOON + 2 * HOUR), "")
})

test("a mute changes a copy and can be lifted", () => {
  const before = S.emptyMutes()
  const m = S.setMute(before, "app", "chat", S.FOREVER)
  assert.deepStrictEqual(before, S.emptyMutes())
  assert.deepStrictEqual(S.setMute(m, "app", "chat", 0), S.emptyMutes())
  assert.strictEqual(S.setMute(m, "workspace", 0, S.FOREVER), m)
  assert.strictEqual(S.setMute(m, "nothing", "x", S.FOREVER), m)
})

test("mutes end by themselves, and the next end is known", () => {
  let m = S.setMute(S.emptyMutes(), "all", "", NOON + HOUR)
  m = S.setMute(m, "app", "chat", NOON + 2 * HOUR)
  m = S.setMute(m, "workspace", 2, S.FOREVER)
  assert.strictEqual(S.nextEnd(m, NOON), NOON + HOUR)
  const early = S.prune(m, NOON)
  assert.strictEqual(early.ended, false)
  assert.strictEqual(early.mutes, m)
  const later = S.prune(m, NOON + 90 * 60)
  assert.strictEqual(later.ended, true)
  assert.deepStrictEqual(later.mutes, { all: 0, apps: { chat: NOON + 2 * HOUR }, workspaces: { 2: S.FOREVER } })
  assert.strictEqual(S.nextEnd(later.mutes, NOON + 3 * HOUR), 0)
})

test("the senders are listed with their last workspace, their count and their mute", () => {
  const list = [
    entry("a", NOON, { source: "Chat", workspace: 0 }),
    entry("b", NOON - 1, { source: "Chat", workspace: 4 }),
    entry("c", NOON - 2, { source: "mail.example.com", app: "Browser", workspace: 2 })
  ]
  const m = S.setMute(S.setMute(S.emptyMutes(), "app", "chat", S.FOREVER), "app", "gone", NOON + HOUR)
  const apps = S.apps(list, m, NOON)
  assert.deepStrictEqual(apps.map(a => [a.key, a.name, a.count, a.workspace, a.until]), [
    ["chat", "Chat", 2, 4, S.FOREVER],
    ["mail.example.com", "mail.example.com", 1, 2, 0],
    ["gone", "gone", 0, 0, NOON + HOUR]
  ])
})

test("settings survive a write and a read", () => {
  const m = S.setMute(S.setMute(S.emptyMutes(), "app", "chat", S.FOREVER), "workspace", 3, NOON + HOUR)
  const read = S.parseSettings(S.serialiseSettings(m, 30))
  assert.deepStrictEqual(read, { mutes: m, keepDays: 30 })
})

test("a settings file that is not one gives the defaults", () => {
  const defaults = { mutes: S.emptyMutes(), keepDays: 7 }
  for (const bad of ["", "nonsense", "[]", "null", '{"mutes": 5, "keepDays": "x"}'])
    assert.deepStrictEqual(S.parseSettings(bad), defaults)
  const odd = S.parseSettings('{"mutes": {"all": "yes", "apps": {"chat": -5, "ok": -1}, "workspaces": {"x": 1, "2": 99}}}')
  assert.deepStrictEqual(odd.mutes, { all: 0, apps: { ok: -1 }, workspaces: { 2: 99 } })
})

test("the list survives a write and a read, newest first", () => {
  const list = [entry("b", NOON, { workspace: 2, read: true, reason: "expired" }), entry("a", NOON - 5)]
  assert.deepStrictEqual(S.parseEntries(S.serialiseEntries(list)), list)
  assert.deepStrictEqual(S.parseEntries(S.serialiseEntries(list.slice().reverse())).map(e => e.key), ["b", "a"])
})

test("a list file that is not one gives an empty list; bad rows are left out", () => {
  for (const bad of ["", "nonsense", "{}", "null"]) assert.deepStrictEqual(S.parseEntries(bad), [])
  const text = JSON.stringify([{ key: "ok", ts: NOON }, { key: "ok", ts: NOON }, { key: "../bad", ts: NOON }, { key: "nots" }, 7, null])
  assert.deepStrictEqual(S.parseEntries(text).map(e => e.key), ["ok"])
})

test("the daemon's own sanitiser is applied to every stored row", () => {
  const text = JSON.stringify([{ key: "a", ts: NOON, summary: "secret", workspace: 2 }])
  const read = S.parseEntries(text, row => ({ key: row.key, ts: row.ts, summary: "[redacted]" }))
  assert.deepStrictEqual(read.map(e => [e.summary, e.workspace]), [["[redacted]", 2]])
})
