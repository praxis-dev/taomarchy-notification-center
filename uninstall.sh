#!/bin/bash
# Switches the shell back to Omarchy's own notifications and removes the copy
# and the hook. The list and the mutes stay in
# ~/.local/state/omarchy/notification-center; delete that folder to drop them.
set -euo pipefail
id="${USER:-$(id -un)}.notifications"
omarchy-plugin-disable "$id" || true
rm -f "$HOME/.config/omarchy/hooks/post-update.d/notification-center"
rm -rf "$HOME/.config/omarchy/plugins/$id"
omarchy-shell -q shell rescanPlugins || true
# Omarchy's own daemon starts with the shell.
[[ $(omarchy-shell -q notifications ping 2>/dev/null) == ok ]] || omarchy-restart-shell
