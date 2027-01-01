#!/bin/sh
# Stands in for a program of the host: fake.dart does the work of them all.
tool="${0##*/}"
if [ "$tool" = systemd-run ]; then
    echo "systemd-run $*" >> "$WORLD/calls"
    while [ "$1" != -- ]; do shift; done
    shift
    exec "$@"
fi
exec "$FAKE" "$tool" "$@"
