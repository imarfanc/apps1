#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=build/ArfanHtml2.app
c=$app/Contents
mkdir -p "$c"/{Resources,Frameworks,MacOS}
profile=debug
flags=()
if [[ ${1:-} == --release ]]; then profile=release; flags+=(--release); shift; fi
bridge=$(cargo build ${flags[@]+"${flags[@]}"} --message-format=json-render-diagnostics | python3 -c 'import json,sys
for line in sys.stdin:
 m=json.loads(line)
 if m.get("reason")=="build-script-executed" and any(k=="BRIDGE_DIR" for k,v in m["env"]): print(m["out_dir"])')
test -n "$bridge"
cp "$bridge/libNativeLibrary.dylib" "$c/Frameworks/"
cp "target/$profile/arfanhtml2" "$c/MacOS/ArfanHtml2"
cp Resources/Info.plist "$c/"
cp -R Resources/Web "$c/Resources/"
mkdir -p build/AppIcon.iconset
for n in 16 32 128 256 512; do
 for scale in 1 2; do
 suffix=''; if [[ $scale == 2 ]]; then suffix=@2x; fi
 sips -z $((n*scale)) $((n*scale)) Resources/AppIcon.png --out "build/AppIcon.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
 done
done
iconutil -c icns build/AppIcon.iconset -o "$c/Resources/AppIcon.icns"
sign=(--force --sign "${SIGN_IDENTITY:--}")
if [[ ${SIGN_IDENTITY:--} != - ]]; then sign+=(--options runtime); fi
codesign "${sign[@]}" "$c/Frameworks/libNativeLibrary.dylib"
codesign "${sign[@]}" "$app"
codesign --verify --deep --strict "$app"
case ${1:-} in
 --selftest) "$c/MacOS/ArfanHtml2" --selftest;;
 --window-test) ARFAN_WINDOW_TEST=1 "$c/MacOS/ArfanHtml2";;
 --run) open "$app";;
esac
