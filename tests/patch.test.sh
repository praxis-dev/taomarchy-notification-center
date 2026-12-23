#!/bin/bash
# The patch applies to the packaged notification plugin: every line it
# replaces is there exactly once.
set -euo pipefail
here="$(dirname "$(readlink -f "$0")")"
src="${OMARCHY_PATH:-/usr/share/omarchy}/shell/plugins/notifications"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -aL "$src/." "$stage/"
chmod -R u+w "$stage"
python3 "$here/../patch.py" "$stage"
grep -q "center.take(key, reason" "$stage/Service.qml"
grep -q "inlineReplySupported: true" "$stage/Service.qml"
echo "patch applies"
