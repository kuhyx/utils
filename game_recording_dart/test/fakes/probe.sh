#!/bin/sh
# ffprobe and ffmpeg for a film that is three lines of text: its start, its
# format and its packets. $CALLS takes every call.
{ printf '%s' "${0##*/}"; printf ' <%s>' "$@"; echo; } >>"$CALLS"
for last; do :; done
if [ "${0##*/}" = ffmpeg ]; then
  case "$*" in *ffmetadata*) cat "${10}" >>"$CALLS" ;; esac
  while [ "$1" != -i ]; do shift; done
  read -r first <"$2"
  [ "$first" != 0.5 ] || { echo 'no space left' >&2; exit 4; }
  exec cat "$2" >"$last"
fi
{ read -r start; read -r format; read -r packets; } <"$last"
case "$*" in
  *csv=p=0*) answer=$start ;;
  *format=*) answer=$format ;;
  *) answer=$packets ;;
esac
[ "$answer" != FAIL ] || { echo 'moov atom not found' >&2; exit 3; }
printf '%s\n' "$answer"
