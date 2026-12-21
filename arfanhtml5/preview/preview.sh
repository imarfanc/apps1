#!/bin/bash
set -eu
cd "$(dirname "$0")"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
for view in sidebar settings; do
  mkdir "$root/$view"
  ln -s "$PWD/../Resources/Web/$view/"* "$PWD/../Resources/vendor/ui.js" "$PWD/../Resources/svgs" "$root/$view/"
done
ln -s "$PWD/../Resources/AppIcon.png" "$root/settings/icon.png"
ln -s "$PWD/index.html" "$PWD/preview.js" "$root/"
python3 serve.py "$root"
