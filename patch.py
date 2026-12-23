#!/usr/bin/env python3
"""Turns a copy of Omarchy's notification plugin into one with a notification
center. Usage: patch.py <plugin folder>. Every replacement must match exactly
once, or the patch fails. What the center itself does is in center/, copied
into the folder beside these files; here are only the lines of the daemon
that hand it its work."""
import pathlib
import sys

folder = pathlib.Path(sys.argv[1])

SERVICE = [
    # The center lives in the daemon.
    (
        "  property var shell: null\n",
        "  property var shell: null\n"
        "\n"
        "  // Where a card goes when it leaves the screen (Center.qml).\n"
        "  Center {\n"
        "    id: center\n"
        "    service: service\n"
        "  }\n",
    ),
    # Every card shows for the same few seconds, also a critical or a sticky
    # one: it waits in the center, not on the screen.
    (
        "    if (urgency === NotificationUrgency.Critical) return 0\n"
        "    var base = urgency === NotificationUrgency.Low ? lowDuration : normalDuration\n"
        "    return Math.min(maxDuration, Math.max(base, requested > 0 ? requested : 0))\n",
        "    return center.cardDuration\n",
    ),
    (
        "    row.duration = row.sticky ? 0 : durationFor(notification.urgency, row.expireTimeout)\n",
        "    row.duration = durationFor(notification.urgency, row.expireTimeout)\n",
    ),
    # A muted app or workspace is quiet the way Do Not Disturb is.
    (
        "    var muted = Delivery.quietReason(row, doNotDisturb, fullscreenOn(targetDisplayName))\n",
        "    var muted = Delivery.quietReason(row, doNotDisturb, fullscreenOn(targetDisplayName))\n"
        "    if (!muted) muted = center.muteReason(row)\n",
    ),
    # What quiet keeps off the screen goes to the center, with its sender.
    (
        "      if (!Delivery.isEphemeral(row)) {\n"
        "        storeRecord(row, muted)\n",
        "      if (!Delivery.isEphemeral(row)) {\n"
        "        center.takeQuiet(key, row, muted)\n",
    ),
    # So does every card that closes; one that ran out of time keeps its
    # sender there, so release() below finds nothing to close.
    (
        "    releaseLive(key)\n"
        "    release(key, reason)\n",
        "    releaseLive(key)\n"
        "    center.take(key, reason, at >= 0 ? toasts.get(at) : null)\n"
        "    release(key, reason)\n",
    ),
    # The center is the history now.
    (
        "  function storeRecord(row, reason) {\n",
        "  function storeRecord(row, reason) {\n"
        "    if (center) return\n",
    ),
    # A card its sender took back while it was on screen stays out of the center.
    (
        "      delete service.refs[key]\n"
        "      service.refsRevision += 1\n",
        "      delete service.refs[key]\n"
        "      service.refsRevision += 1\n"
        "      center.senderClosed(key)\n",
    ),
    # The workspace of each window, for "which workspace" and its mute.
    (
        "                              pid: Number((ipc && ipc.pid) || 0),\n",
        "                              pid: Number((ipc && ipc.pid) || 0),\n"
        "                              workspace: Number((ipc && ipc.workspace && ipc.workspace.id) || 0),\n",
    ),
    # A sender that takes a reply gets a Reply button on its card. The reply
    # action itself is not a button: it needs the text.
    (
        '      if (identifier === "default") {\n'
        "        // The card click already runs it.\n",
        '      if (identifier === "inline-reply") continue\n'
        '      if (identifier === "default") {\n'
        "        // The card click already runs it.\n",
    ),
    (
        "      out.push({ id: identifier, text: label })\n"
        "    }\n"
        "    return out\n",
        "      out.push({ id: identifier, text: label })\n"
        "    }\n"
        '    if (ref.hasInlineReply === true) out.push({ id: "taomarchy-reply", text: center.replyLabel })\n'
        "    return out\n",
    ),
    (
        "    if (typeof identifier !== \"string\" || identifier.length > Security.MAX_ACTION_ID) return\n"
        "    invokeSenderAction(key, identifier)\n",
        "    if (typeof identifier !== \"string\" || identifier.length > Security.MAX_ACTION_ID) return\n"
        '    if (identifier === "taomarchy-reply") {\n'
        "      center.replyFromCard(key)\n"
        "      return\n"
        "    }\n"
        "    invokeSenderAction(key, identifier)\n",
    ),
    # Senders are told that a reply can be typed here.
    (
        "    persistenceSupported: true\n",
        "    persistenceSupported: true\n"
        "    inlineReplySupported: true\n",
    ),
    # Taking a notification away by its summary takes it out of the center too.
    (
        '      return service.dismissBySummary(summary) ? "ok" : "none"\n',
        "      var shelved = center.removeBySummary(summary)\n"
        '      return service.dismissBySummary(summary) || shelved ? "ok" : "none"\n',
    ),
    # The key that brought the last few cards back opens the center; and the
    # center's own commands.
    (
        '    function showHistory(): string { service.replayHistory(); return "ok" }\n',
        '    function showHistory(): string { return center.requestOpen() ? "ok" : "none" }\n'
        "\n"
        "    // The center as it stands, for scripts to check.\n"
        "    function centerState(): string { return center.stateJson() }\n"
        "\n"
        "    // kind: all, app or workspace; choice: hour, hours8, tomorrow, forever or minutes.\n"
        "    function centerMute(kind: string, name: string, choice: string): string {\n"
        '      return center.setMute(kind, name, choice) ? "ok" : "none"\n'
        "    }\n"
        "\n"
        '    function centerUnmute(kind: string, name: string): string { center.unmute(kind, name); return "ok" }\n'
        "\n"
        '    function centerOpen(key: string): string { return center.open(key) ? "ok" : "none" }\n'
        "\n"
        '    function centerReply(key: string, text: string): string { return center.reply(key, text) ? "ok" : "none" }\n'
        "\n"
        '    function centerInvoke(key: string, action: string): string { return center.invoke(key, action) ? "ok" : "none" }\n'
        "\n"
        '    function centerRemove(key: string): string { center.remove(key); return "ok" }\n'
        "\n"
        '    function centerRemoveAll(): string { center.removeAll(); return "ok" }\n',
    ),
]

STORE = [
    # A card that comes back after a restart shows as long as any other.
    (
        "  row.duration = row.urgency === 2 || row.sticky ? 0 : RESTORE_GRACE\n",
        "  row.duration = 5000\n",
    ),
]


def apply(name, edits):
    path = folder / name
    text = path.read_text()
    for old, new in edits:
        count = text.count(old)
        if count != 1:
            sys.exit(f"{name}: expected one match, found {count}, for:\n{old}")
        text = text.replace(old, new)
    path.write_text(text)


apply("Service.qml", SERVICE)
apply("Store.js", STORE)
