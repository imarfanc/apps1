#!/bin/bash
set -eu
cd "$(dirname "$0")"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir "$root/Resources"
ln -s "$PWD/../Resources/Layouts" "$PWD/../Resources/Words" "$PWD/../Resources/AppIcon.png" "$root/Resources/"
ln -s "$PWD/"*.{html,mjs,css} "$root/"
server=../build/preview-server
if [[ ! -x "$server" || serve.swift -nt "$server" || preview.sh -nt "$server" ]]; then
  mkdir -p ../build
  xcrun swiftc -swift-version 6 serve.swift -o "$root/preview-server"
  mv -f "$root/preview-server" "$server"
fi
# Keep the terminal attached and forward shutdown before removing the staged files.
"$server" "$root" <&0 &
pid=$!
trap 'kill -TERM "$pid" 2>/dev/null || :; wait "$pid" || :; exit 0' INT TERM HUP
wait "$pid"
