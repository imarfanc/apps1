#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name=ArfanHtml5
app="build/$name.app"
flags=(-Onone)
if [[ ${1:-} == --release ]]; then flags=(-O); shift; fi
sources=(Sources/*.swift)
case ${1:-} in
  --selftest|--ui-test)
    app="build/tests/$name.app"
    flags+=(-D LIVE_TESTS)
    sources+=(tests/unit/*.swift tests/live/*.swift);;
esac
c="$app/Contents"
mkdir -p "$c/MacOS" "$c/Resources"
export MACOSX_DEPLOYMENT_TARGET=14.0
xcrun swiftc "${flags[@]}" -module-name "$name" "${sources[@]}" -o "$c/MacOS/$name"
cp Resources/Info.plist "$c/"
rm -rf "$c/Resources/Web"
cp -R Resources/Web "$c/Resources/"
cp Resources/AppIcon.png "$c/Resources/Web/settings/icon.png"
mkdir -p build/AppIcon.iconset
for n in 16 32 128 256 512; do
 for scale in 1 2; do
 suffix=''; if [[ $scale == 2 ]]; then suffix=@2x; fi
 sips -z $((n*scale)) $((n*scale)) Resources/AppIcon.png --out "build/AppIcon.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
 done
done
iconutil -c icns build/AppIcon.iconset -o "$c/Resources/AppIcon.icns"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app" 2>&1 | sed '/: replacing existing signature$/d' >&2
codesign --verify --strict "$app"
case ${1:-} in
  --run) open "$app";;
  --selftest|--ui-test) "$c/MacOS/$name" "$1";;
esac
