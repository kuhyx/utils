#!/bin/bash
# Build the sick-day window and put it on PATH as `sickdays-picker`.
#
# The `sickdays` command and its sync timer stay as they are: they are still
# the Python ones, installed by ../sickdays/install.sh. Run again after a change.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
readonly BUNDLE="$HOME/.local/share/sickdays-picker"
readonly BIN_DIR="$HOME/.local/bin"

flutter build linux --release

# A copy, so that `flutter clean` cannot take the installed window away.
mkdir -p "$BIN_DIR"
rm -rf "$BUNDLE.new"
cp -R build/linux/x64/release/bundle "$BUNDLE.new"
rm -rf "$BUNDLE"
mv "$BUNDLE.new" "$BUNDLE"
ln -sf "$BUNDLE/sickdays-picker" "$BIN_DIR/sickdays-picker"
echo "installed: $BIN_DIR/sickdays-picker"
