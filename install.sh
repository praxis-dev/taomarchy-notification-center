#!/bin/bash
# Installs the post-update hook, builds the notification daemon with its
# center and switches the shell to it.
set -euo pipefail
here="$(dirname "$(readlink -f "$0")")"
id="${USER:-$(id -un)}.notifications"
hook="$HOME/.config/omarchy/hooks/post-update.d/notification-center"
mkdir -p "$(dirname "$hook")"
printf '#!/bin/bash\nexec %q\n' "$here/rebuild" >"$hook"
chmod +x "$hook"
"$here/rebuild"
for (( attempt = 0; attempt < 40; attempt++ )); do
  omarchy-plugin-list --json | jq -e --arg id "$id" 'any(.[]; .id == $id)' >/dev/null && break
  sleep 0.05
done
# Enabling the copy turns Omarchy's own daemon off and puts the bell on the
# bar; disabling it turns Omarchy's own back on.
omarchy-plugin-enable "$id"
# The daemon is kept loaded across plugin reloads, so a shell that still runs
# the other one is restarted.
for (( attempt = 0; attempt < 20; attempt++ )); do
  [[ $(omarchy-shell -q notifications centerState 2>/dev/null) == \{* ]] && exit 0
  sleep 0.1
done
omarchy-restart-shell
