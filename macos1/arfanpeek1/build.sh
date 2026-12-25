#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name=ArfanPeek1
app="build/$name.app"
flags=(-Onone)
if [[ ${1:-} == --release ]]; then flags=(-O); shift; fi
if [[ ${1:-} == --install ]]; then flags=(-O); fi
action=${1:-}
if (( $# > 1 )) || [[ -n $action && $action != --run && $action != --install && $action != --selftest ]]; then
  echo "Usage: ./build.sh [--release] [--run | --install | --selftest]" >&2
  exit 2
fi
bold='' cyan='' green='' reset=''
if [[ -t 1 && -z ${NO_COLOR+x} && ${TERM:-} != dumb ]]; then
  bold=$'\033[1m'; cyan=$'\033[1;36m'; green=$'\033[1;32m'; reset=$'\033[0m'
fi
step=0
total=3
if [[ -n $action ]]; then total=4; fi
progress() { step=$((step+1)); printf '  %s[%d/%d]%s  %s\n' "$cyan" "$step" "$total" "$reset" "$1"; }

sources=(Sources/*.swift)
appflags=("${flags[@]}")
if [[ $action == --selftest ]]; then
  app="build/tests/$name.app"
  sources+=(tests/*.swift)
  appflags+=(-D LIVE_TESTS)
fi
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
minimum=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
printf '\n  %s%s%s  v%s\n\n' "$bold" "$name" "$reset" "$version"

macos="$app/Contents/MacOS"
mkdir -p "$macos"
progress 'Compile Swift'
swift=(xcrun swiftc -target "$(uname -m)-apple-macosx$minimum" -swift-version 6 -strict-concurrency=complete -parse-as-library)
"${swift[@]}" "${appflags[@]}" -module-name "$name" "${sources[@]}" -o "$macos/$name" &
compiling=$!
"${swift[@]}" "${flags[@]}" -module-name arfanpeek Tools/arfanpeek.swift Sources/ControlSocket.swift Sources/PageURL.swift -o "$macos/arfanpeek"
wait "$compiling"
progress 'Bundle resources'
resources="$app/Contents/Resources"
mkdir -p "$resources"
cp Resources/Info.plist "$app/Contents/"
if [[ $action == --selftest ]]; then
  # Its own identity, so macOS never mistakes the test copy for the app.
  plutil -replace CFBundleIdentifier -string io.github.imarfanc.arfanpeek1.tests "$app/Contents/Info.plist"
fi
cp Resources/vendor/shiki.js Resources/vendor/LICENSES.txt "$resources/"
rm -rf "$resources/presets" "$resources/Web"
cp -R Resources/presets Resources/Web Resources/legacy-halves.yaml "$resources/"
if [[ ! -f "$resources/AppIcon.icns" || Resources/AppIcon.png -nt "$resources/AppIcon.icns" ]]; then
  iconset="$(dirname "$app")/AppIcon.iconset"
  mkdir -p "$iconset"
  for n in 16 32 128 256 512; do
    sips -z $n $n Resources/AppIcon.png --out "$iconset/icon_${n}x${n}.png" >/dev/null
    sips -z $((n*2)) $((n*2)) Resources/AppIcon.png --out "$iconset/icon_${n}x${n}@2x.png" >/dev/null
  done
  iconutil -c icns "$iconset" -o "$resources/AppIcon.icns"
fi
progress 'Sign and verify'
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$macos/arfanpeek" 2>&1 | sed '/: replacing existing signature$/d' >&2
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app" 2>&1 | sed '/: replacing existing signature$/d' >&2
codesign --verify --strict "$app"
# macOS caches an app's icon by the date of its folder, which updating files inside does not change.
# Copying over an installed app keeps the old date too, so --install swaps the whole folder.
touch "$app"

case $action in
  --run) progress 'Open app'; open "$app";;
  --install)
    applications=${APPLICATIONS_DIR:-/Applications}
    destination="$applications/$name.app"
    progress "Install in $applications"
    if [[ -e $destination && $(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist" 2>/dev/null) != $(plutil -extract CFBundleIdentifier raw Resources/Info.plist) ]]; then
      echo "Cannot install: $destination is another app." >&2
      exit 1
    fi
    staging=$(mktemp -d "$applications/.$name.XXXXXXXX")
    trap 'rm -rf "$staging"' EXIT
    ditto "$app" "$staging/new.app"
    codesign --verify --strict "$staging/new.app"
    if [[ -e $destination ]]; then mv "$destination" "$staging/old.app"; fi
    if ! mv "$staging/new.app" "$destination"; then
      if [[ -e $staging/old.app ]]; then mv "$staging/old.app" "$destination"; fi
      exit 1
    fi
    touch "$destination";;
  --selftest)
    progress 'Run self-test'
    test_home=$(mktemp -d "$PWD/build/tests/home.XXXXXXXX")
    trap 'rm -rf "$test_home"' EXIT
    ARFANPEEK_HOME="$test_home" "$macos/$name";;
esac
if [[ $action != --selftest ]]; then ln -sfn "$name.app/Contents/MacOS/arfanpeek" build/arfanpeek; fi
printf '\n  %s✓%s  Built %s in %ss\n\n' "$green" "$reset" "$app" "$SECONDS"
