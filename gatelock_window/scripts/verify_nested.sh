#!/bin/bash
# Both versions of a lock on hidden X servers. See tool/verify_nested.dart.
# Needs: Xvfb, xdotool, setxkbmap, python-xlib, and GTK as each lock does.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# Each time: a build of yesterday would test the code of yesterday.
flutter build linux --release
exec dart run tool/verify_nested.dart "$@"
