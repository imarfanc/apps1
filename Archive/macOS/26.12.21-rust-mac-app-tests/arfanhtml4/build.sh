#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=build/ArfanHtml4.app
if [[ ${1:-} == --selftest || ${1:-} == --ui-test ]]; then app=build/tests/ArfanHtml4.app; fi
c=$app/Contents
mkdir -p "$c"/{Resources,Frameworks,MacOS}
profile=debug
flags=()
if [[ $app == build/tests/* ]]; then flags+=(--features live-tests); fi
if [[ ${1:-} == --release ]]; then profile=release; flags+=(--release); shift; fi
bridge=$(cargo build ${flags[@]+"${flags[@]}"} --message-format=json-render-diagnostics | python3 -c 'import json,sys
for line in sys.stdin:
 m=json.loads(line)
 if m.get("reason")=="build-script-executed" and any(k=="BRIDGE_DIR" for k,v in m["env"]): print(m["out_dir"])')
test -n "$bridge"
cp "$bridge/libNativeLibrary.dylib" "$c/Frameworks/"
cp "target/$profile/arfanhtml4" "$c/MacOS/ArfanHtml4"
cp Resources/Info.plist "$c/"
# Mirror the bundled UI so moved or deleted files cannot linger in the app.
mkdir -p "$c/Resources/Web"
rsync -a --delete Resources/Web/ "$c/Resources/Web/"
cp Resources/AppIcon.png "$c/Resources/Web/settings/icon.png"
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
sign_target() {
    # Only omit the normal replacement notice. Preserve diagnostics and exit status.
    codesign "${sign[@]}" "$1" 2>&1 | sed '/: replacing existing signature$/d' >&2
}
sign_target "$c/Frameworks/libNativeLibrary.dylib"
sign_target "$app"
codesign --verify --deep --strict "$app"
case ${1:-} in
 --selftest) cargo test; "$c/MacOS/ArfanHtml4" --catalog-test;;
 --ui-test) python3 tests/live/network.py "$c/MacOS/ArfanHtml4";;
 --run) open "$app";;
esac
