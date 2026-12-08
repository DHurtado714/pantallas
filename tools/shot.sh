#!/bin/zsh
# Screenshot of the running Pantallas window.  Usage: tools/shot.sh <output.png>
# Requires screen-recording permission for the terminal. Then view/resize with `sips -Z 1100 in.png --out out.png`.
here="${0:A:h}"
id=$(swift "$here/winid.swift" 2>/dev/null | head -1)
[ -z "$id" ] && { echo "Pantallas window not found (is the app running?)" >&2; exit 1; }
screencapture -x -o -l"$id" "$1" && echo "$1"
