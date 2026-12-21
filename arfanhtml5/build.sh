#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name=ArfanHtml5
app="build/$name.app"
flags=(-Onone)
if [[ ${1:-} == --release ]]; then flags=(-O); shift; fi
if (( $# > 1 )) || [[ $# == 1 && $1 != --run && $1 != --selftest && $1 != --ui-test ]]; then
  echo "Usage: ./build.sh [--release] [--run | --selftest | --ui-test]" >&2
  exit 2
fi
sources=(Sources/*.swift)
case ${1:-} in
  --selftest|--ui-test)
    app="build/tests/$name.app"
    flags+=(-D LIVE_TESTS)
    sources+=(tests/unit/*.swift tests/live/*.swift);;
esac
c="$app/Contents"
mkdir -p "$c/MacOS" "$c/Resources"
minimum=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
xcrun swiftc -target "$(uname -m)-apple-macosx$minimum" -swift-version 6 -strict-concurrency=complete "${flags[@]}" -module-name "$name" "${sources[@]}" -o "$c/MacOS/$name"
cp Resources/Info.plist "$c/"
rm -rf "$c/Resources/Web"
cp -R Resources/Web "$c/Resources/"
# WKWebView blocks file:// CSS masks. Embed the same editable SVGs as data URLs.
{
  echo ':root {'
  for svg in Resources/svgs/*.svg; do
    printf '  --icon-%s: url("data:image/svg+xml;base64,%s");\n' "$(basename "$svg" .svg)" "$(base64 < "$svg" | tr -d '\n')"
  done
  echo '}'
} > build/icons.css
mkdir -p "$c/Resources/Web/sidebar/svgs"
cp Resources/svgs/sidebar.svg "$c/Resources/Web/sidebar/svgs/"
for view in sidebar settings; do
  cat build/icons.css >> "$c/Resources/Web/$view/$view.css"
  cp Resources/vendor/ui.js "$c/Resources/Web/$view/"
done
cp Resources/vendor/LICENSES.txt "$c/Resources/"
cp Resources/AppIcon.png "$c/Resources/Web/settings/icon.png"
if [[ ! -f build/AppIcon.icns || Resources/AppIcon.png -nt build/AppIcon.icns || build.sh -nt build/AppIcon.icns ]]; then
  mkdir -p build/AppIcon.iconset
  for n in 16 32 128 256 512; do
    for scale in 1 2; do
      suffix=''; if [[ $scale == 2 ]]; then suffix=@2x; fi
      sips -z $((n*scale)) $((n*scale)) Resources/AppIcon.png --out "build/AppIcon.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
    done
  done
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$c/Resources/"
codesign --force --options runtime --entitlements Resources/ArfanHtml5.entitlements --sign "${SIGN_IDENTITY:--}" "$app" 2>&1 | sed '/: replacing existing signature$/d' >&2
codesign --verify --strict "$app"
case ${1:-} in
  --run) open "$app";;
  --selftest|--ui-test) "$c/MacOS/$name" "$1";;
esac
