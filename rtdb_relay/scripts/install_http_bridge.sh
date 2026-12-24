#!/bin/bash
# Installs one phone bridge (rtdb_relay.http_bridge) on this PC as a systemd
# user service, or refreshes it, and waits until it is connected. Every app's
# deploy script calls this one; all bridges share one venv, a copy of this
# checkout, so that work in the checkout does not change a running bridge.
#
# Usage: install_http_bridge.sh UNIT DESCRIPTION BRIDGE-ARGS...
#   install_http_bridge.sh pacman-phone-bridge "Pacman: the phone's way in" \
#       --app pacman_gui --root pacmangui/v1 --base http://127.0.0.1:47433 \
#       -- systemd-run --user ... pacman-yay-gui serve --no-window
# The command after -- must move the server out of the bridge's unit
# (systemd-run --user), or a restart of the bridge stops the server.

set -euo pipefail

(($# >= 3)) || { sed -n '2,13s/^# \{0,1\}//p' "$0" >&2; exit 2; }

SOURCE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SOURCE
readonly UNIT="$1" DESCRIPTION="$2"
shift 2
readonly VENV="$HOME/.local/share/rtdb-http-bridge/venv"
readonly UNIT_FILE="$HOME/.config/systemd/user/$UNIT.service"

# A word for ExecStart: systemd reads \, ", % and $ itself.
quoted() {
	local word="$1"
	word="${word//\\/\\\\}"
	word="${word//\"/\\\"}"
	word="${word//%/%%}"
	word="${word//\$/\$\$}"
	printf ' "%s"' "$word"
}

[[ -x "$VENV/bin/python" ]] || uv venv --quiet --python 3.15 "$VENV"
uv pip install --quiet --python "$VENV/bin/python" --reinstall-package rtdb-relay "$SOURCE"

mkdir -p "$(dirname "$UNIT_FILE")"
{
	cat <<EOF
# Managed by install_http_bridge.sh in utils/rtdb_relay -- do not edit by hand.
[Unit]
Description=$DESCRIPTION
StartLimitIntervalSec=0

[Service]
EOF
	printf 'ExecStart="%s" -m rtdb_relay.http_bridge' "$VENV/bin/python"
	for word in "$@"; do quoted "$word"; done
	cat <<EOF

Restart=always
RestartSec=15
MemoryMax=300M

[Install]
WantedBy=default.target
EOF
} >"$UNIT_FILE"

systemctl --user daemon-reload
systemctl --user enable --quiet "$UNIT.service"
started="$(date '+%Y-%m-%d %H:%M:%S')"
systemctl --user restart "$UNIT.service"
for _ in {1..40}; do
	sleep 1
	if journalctl --user -u "$UNIT.service" --since "$started" --no-pager | grep "INFO connected" >/dev/null; then
		echo "$UNIT: connected"
		exit 0
	fi
done
journalctl --user -u "$UNIT.service" -n 20 --no-pager >&2
exit 1
