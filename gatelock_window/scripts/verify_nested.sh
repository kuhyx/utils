#!/bin/bash
# Both versions of a lock on hidden X servers. See tool/verify_nested.dart.
# Needs: Xvfb, xdotool, setxkbmap, python-xlib, and GTK as each lock does.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ -x build/linux/x64/release/bundle/gatelock-demo ]] ||
    flutter build linux --release
exec dart run tool/verify_nested.dart "$@"
