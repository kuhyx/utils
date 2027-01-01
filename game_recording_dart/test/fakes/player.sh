#!/bin/sh
# mpv: says what it would play.
{ printf '%s' "${0##*/}"; printf ' <%s>' "$@"; echo; } >>"$CALLS"
exit 6
