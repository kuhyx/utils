#!/bin/bash
# Mount a packed image: writable ~/sdk/flutter-slim, ~/.pub-cache and ~/.dartServer.
# Nothing is unpacked; what a job writes lands beside the image.
set -Eeuo pipefail
base=~/.flutter-setup
# All or nothing: the fallback needs these folders empty.
trap 'sudo umount -q ~/.dartServer ~/.pub-cache ~/sdk/flutter-slim "$base/image" || true' ERR
mkdir -p "$base/image"
sudo mount -t squashfs -o loop,ro "$1" "$base/image"
over() {
    mkdir -p "$base/$1-new" "$base/$1-work" "$2"
    sudo mount -t overlay overlay -o "lowerdir=$base/image/$1,upperdir=$base/$1-new,workdir=$base/$1-work" "$2"
}
over sdk ~/sdk/flutter-slim
over pub ~/.pub-cache
over analysis ~/.dartServer
