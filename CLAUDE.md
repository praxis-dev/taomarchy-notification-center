# Notification center

Public, open source, part of taomarchy (interface tweaks for Omarchy). Keep
every detail of a real setup out of code, tests, commits and the README: no
user or host names, no paths of a real home folder, no accounts, no real
notification text, no lists of what one person has installed.

- Never edit `/usr/share/omarchy`; an Omarchy update must not undo or break
  the tweak without saying so.
- The README is the user's page: what changes for them, install, remove.
- `patch.py` is the whole change to Omarchy's daemon: exact lines and what
  replaces them, each matching exactly once or the rebuild fails. Keep it to
  the lines that hand work to `center/`; behaviour goes into `center/`.
- `center/CenterStore.js` has no QML in it and is tested with `node --test`.
  `center/Center.qml` is the list inside the daemon; `center/CenterPanel.qml`
  is the bar widget and its panel.
- A card that expires is shelved with its sender's object still tracked
  (`Center.adopt`): never call `expire()` on it, or the sender's buttons and
  reply stop working from the list.
- Omarchy hands a bar widget no service, not even its own plugin's, and loads
  a shared script once for each half. The two halves meet through a beacon
  object that `Center.qml` registers in the shell's `IpcRegistry` (from
  `qs.Commons`) under the target `taomarchy.notification-center`. If Omarchy
  starts handing a plugin's bar widget its own service, use that instead.
- The daemon is `keepLoaded`: a rebuilt copy is taken at the next start of
  the shell, not on save.
- Try a change in a test desktop: `NO_RESCAN=1 DEST=<copy of ~/.config/omarchy>/plugins ./rebuild`,
  the copy listed in that `shell.json` (`bar.layout.centerEnd`, and
  `omarchy.notifications` in `disabledPlugins`), then restart that desktop's
  shell. The test desktop has a session bus of its own: reach it from outside
  through `/proc/<pid of its quickshell>/root` and the path in that process's
  `DBUS_SESSION_BUS_ADDRESS`.

```
node --test tests/ && tests/patch.test.sh
```
