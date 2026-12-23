# Notification center

Omarchy shows a notification as a card in the corner of the screen, and once
the card is gone there is no place to read it again. This tweak adds that
place: a bell in the bar with a panel that lists every notification.

- A card shows for five seconds, whatever its sender asked for, and is then
  in the list. That holds for the ones that used to stay on screen until
  answered too (critical ones, an agent's question): they wait in the list,
  and the bell turns to the warning color while one of them is unread.
- The bell shows how many notifications you have not looked at. Opening the
  panel and closing it again counts as looking.
- The list is grouped by day, newest first. Each entry says which app sent it,
  the workspace that app's window was on, and when.
- A click on an entry takes you to the app's window, on whatever workspace it
  is, and to the conversation when the app supports that.
- An entry shows two lines of its text. When there is more, an arrow appears
  on the entry under the pointer and opens the whole text.
- An entry can be deleted, and so can the whole list.
- "Mute all", "Mute app" and the mute of a workspace each ask for how long:
  an hour, eight hours, until tomorrow morning, or until you unmute. A muted
  notification shows no card and goes straight to the list.
- Settings (in the panel) list the apps that have sent notifications, with the
  workspace they were last seen on, and the ten workspaces, each with its
  mute; and how long the list keeps an entry (1, 7 or 30 days, at most 500).
- An app that takes a reply from its notification gets a "Reply" button on its
  card and a reply field in the list, also after the card has gone. The
  sender's other buttons ("Mark as read") stay with the entry too.
- A notification that its sender takes back (the message was read on the
  phone, the question was answered) leaves the list by itself.

"Mute all" is Omarchy's own "silence notifications", with an end. Its key,
menu entry and bar indicator work as before. A right click on the bell mutes
all until you unmute.

## Which apps take a reply

A reply is sent by the app, not by this tweak: the app has to offer it in its
notification (the `inline-reply` action of the notification protocol, as KDE
Plasma uses it). Telegram Desktop does. Signal Desktop and Discord do not:
their programs carry no such action. A web app such as WhatsApp gets it only
when the site asks the browser for a text reply. Apps that do not offer it get
no reply field; a click opens their conversation instead. To see what an app offers,
let it notify and run `omarchy-shell notifications centerState`: its entry
says `"reply": true` or `false`.

## Commands

```
omarchy-shell <user>.notifications toggle     # open or close the panel
omarchy-shell <user>.notifications settings   # open it on its settings
omarchy-shell notifications centerState       # the list and the mutes, as JSON
omarchy-shell notifications centerMute app "telegram desktop" hour
omarchy-shell notifications centerMute workspace 3 forever
omarchy-shell notifications centerMute all "" tomorrow
omarchy-shell notifications centerUnmute app "telegram desktop"
```

The last argument of `centerMute` is `hour`, `hours8`, `tomorrow`, `forever`
or a number of minutes. The key that used to bring the last few cards back
(Super + Shift + Alt + comma) opens the panel.

## How it works

The notification daemon is not stored here. `rebuild` makes it from the one
packaged with Omarchy: it copies that plugin to
`~/.config/omarchy/plugins/<user>.notifications`, adds the files in `center/`
(the list, the mutes and the panel) and `patch.py` replaces a few lines of the
daemon so that it hands every card that closes to the list. A post-update hook
runs `rebuild` at the end of every `omarchy update`, so the copy always
carries the current Omarchy code.

A card that runs out of time is not reported to its sender as closed: the
sender still sees it as shown, which is what keeps its buttons and its reply
working from the list. It is reported as closed when you delete the entry or
when the list drops it for its age.

If an update changes one of the replaced lines, the rebuild fails with a
desktop notification and the previous copy stays in use. Fix the line in
`patch.py` and run `./rebuild`.

The list and the mutes are kept in
`~/.local/state/omarchy/notification-center/`, readable only by you. The list
holds the text of your notifications for as long as it keeps them.
Verification codes are stored blanked out, as Omarchy does.

## Install

```
git clone https://github.com/praxis-dev/taomarchy-notification-center ~/.local/share/taomarchy-notification-center
cd ~/.local/share/taomarchy-notification-center
./install.sh
```

It installs the hook
(`~/.config/omarchy/hooks/post-update.d/notification-center`), builds the copy
and enables it, which turns Omarchy's own notification daemon off and puts the
bell at the end of the bar. Move it with `omarchy bar put`.

## Remove

```
./uninstall.sh
```

Omarchy's own notifications come back.

## Tests

```
node --test tests/ && tests/patch.test.sh
```
