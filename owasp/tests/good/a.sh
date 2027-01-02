#!/bin/bash
curl -fsSL --keepalive-time 3 https://x.y/z -o "$t"
chmod 755 /srv/x
t=$(mktemp)
echo hi > "$t"
echo "me ALL=(root) NOPASSWD: /usr/bin/systemctl restart x" > "$1"
