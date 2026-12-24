#!/bin/bash
# Download <url> to <file> in parallel pieces; one stream gets only a fraction of a runner's line.
set -euo pipefail
start=$EPOCHREALTIME
url=$1 file=$2 parts=${3:-8}
# GitHub answers with a signed address; asking once saves a redirect per piece.
direct=$(curl -sSf --retry 2 -o /dev/null -w '%{redirect_url}' "$url")
size=$(curl -sSf --retry 2 -r 0-0 -D - -o /dev/null "${direct:-$url}" | tr -d '\r' | sed -n 's|^[Cc]ontent-[Rr]ange: bytes 0-0/||p')
step=$(((size + parts - 1) / parts))
truncate -s "$size" "$file"
pids=()
for ((i = 0; i < parts; i++)); do
    from=$((i * step)) to=$(((i + 1) * step - 1))
    ((to < size)) || to=$((size - 1))
    curl -sSf --retry 3 -r "$from-$to" "${direct:-$url}" |
        dd of="$file" bs=1M seek="$from" oflag=seek_bytes conv=notrunc iflag=fullblock status=none &
    pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done
echo "downloaded $((size / 1000000)) MB in $(((${EPOCHREALTIME/./} - ${start/./}) / 1000)) ms"
