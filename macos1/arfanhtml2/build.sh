#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name=ArfanHtml2
app="build/$name.app"
flags=(-Onone)
if [[ ${1:-} == --release ]]; then flags=(-O); shift; fi
usage() {
  echo "Usage: ./build.sh [--release] [--run | --zip | --zip-arm | --zip-x86 | --install | --install-only | --selftest | --ui-test]" >&2
  exit 2
}
if (( $# > 1 )); then usage; fi
action=${1:-}
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
count=0
if [[ -f build/count ]]; then
  count=$(cat build/count)
  [[ $count =~ ^[1-9][0-9]*$ ]] || count=0
fi
bold='' cyan='' green='' reset=''
if [[ -t 1 && -z ${NO_COLOR+x} && ${TERM:-} != dumb ]]; then
  bold=$'\033[1m'; cyan=$'\033[1;36m'; green=$'\033[1;32m'; reset=$'\033[0m'
fi
banner() { printf '\n  %s%s%s  %s%s%s  ·  %s\n\n' "$bold" "$name" "$reset" "$cyan" "$1" "$reset" "$2"; }
step=0
total=3
progress() {
  step=$((step+1))
  printf '  %s[%d/%d]%s  %s\n' "$cyan" "$step" "$total" "$reset" "$1"
}
ok() { printf '  %s✓%s  %s\n' "$green" "$reset" "$1"; }
if [[ $action == --install || $action == --install-only ]]; then
  flags=(-O)
  applications=${APPLICATIONS_DIR:-/Applications}
  destination="$applications/$name.app"
  installed=''
  if [[ -e "$destination" || -L "$destination" ]]; then
    plist="$destination/Contents/Info.plist"
    identifier=$(plutil -extract CFBundleIdentifier raw Resources/Info.plist)
    if [[ -L "$destination" || ! -d "$destination" || $(plutil -extract CFBundleIdentifier raw "$plist" 2>/dev/null) != "$identifier" ]]; then
      echo "Cannot install: $destination is not a matching app bundle." >&2
      exit 1
    fi
    installed=$(plutil -extract CFBundleShortVersionString raw "$plist" 2>/dev/null) || installed=''
    pattern='^[0-9]+([.][0-9]+){0,2}$'
    if [[ ! $installed =~ $pattern || ! $version =~ $pattern ]]; then
      echo 'Cannot compare app versions. Existing copy left unchanged.' >&2
      exit 1
    fi
    # Compare components numerically: 0.10.0 is newer than 0.9.0.
    if awk -v current="$installed" -v target="$version" 'BEGIN {
      split(current,a,"[.]"); split(target,b,"[.]")
      for (i=1; i<=3; i++) if (a[i]+0 != b[i]+0) exit (a[i]+0 < b[i]+0)
    }'; then
      label='Up to date'
      if [[ $installed != "$version" ]]; then label="Keeping installed version (project v$version)"; fi
      banner "v$installed" "$label"
      printf '  %s\n' "$destination"
      if [[ $action == --install ]]; then open "$destination"; ok 'Opened existing app'; fi
      printf '  Local builds: %d · No changes made\n\n' "$count"
      exit 0
    fi
    previous=$(stat -f '%d:%i' "$destination")
  fi
  if [[ ! -d "$applications" || ! -w "$applications" ]]; then
    echo "Cannot install: $applications is not a writable folder." >&2
    exit 1
  fi
fi
sources=(Sources/*.swift)
case $action in
  --zip|--zip-arm|--zip-x86)
    flags=(-O)
    case $action in
      --zip) architectures=(arm64 x86_64);;
      --zip-arm) architectures=(arm64);;
      --zip-x86) architectures=(x86_64);;
    esac
    total=$((4 * ${#architectures[@]}))
    release_dir=build/release
    mkdir -p "$release_dir"
    staging=$(mktemp -d "$release_dir/.package.XXXXXXXX")
    trap 'rm -rf "$staging"' EXIT;;
  --install) total=5;;
  --install-only|--run) total=4;;
  --selftest|--ui-test)
    total=4
    app="build/tests/$name.app"
    flags+=(-D LIVE_TESTS)
    sources+=(tests/unit/*.swift tests/live/*.swift);;
  "") ;;
  *) usage;;
esac
mode=Debug
if [[ ${flags[0]} == -O ]]; then mode=Release; fi
if [[ -n ${installed:-} ]]; then mode="Update v$installed → v$version"; fi
banner "v$version" "$mode"
minimum=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
build_app() {
  local arch=$1 app=$2
  local c="$app/Contents"
  mkdir -p "$c/MacOS" "$c/Resources"
  progress "Compile Swift ($arch)"
  xcrun swiftc -target "$arch-apple-macosx$minimum" -swift-version 6 -strict-concurrency=complete "${flags[@]}" -module-name "$name" "${sources[@]}" -o "$c/MacOS/$name"
  progress 'Bundle resources'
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
  progress 'Sign and verify'
  codesign --force --options runtime --entitlements Resources/ArfanHtml2.entitlements --sign "${SIGN_IDENTITY:--}" "$app" 2>&1 | sed '/: replacing existing signature$/d' >&2
  codesign --verify --strict "$app"
  if [[ $(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -extract 'com\.apple\.security\.device\.audio-input' raw -) != true ]]; then
    echo "Missing microphone entitlement in signed app" >&2
    exit 1
  fi
}

if [[ $action == --zip* ]]; then
  for arch in "${architectures[@]}"; do
    bundle="$staging/$arch/$name.app"
    archive="$staging/$name-$version-$arch.zip"
    build_app "$arch" "$bundle"
    progress "Package and verify $arch ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$bundle" "$archive"
    ditto -x -k "$archive" "$staging/check-$arch"
    extracted="$staging/check-$arch/$name.app"
    codesign --verify --strict "$extracted"
    if [[ $(xcrun lipo -archs "$extracted/Contents/MacOS/$name") != "$arch" ]]; then
      echo "Unexpected executable architecture in $arch ZIP" >&2
      exit 1
    fi
  done
  # Keep previous releases intact until all requested archives pass verification.
  for arch in "${architectures[@]}"; do
    filename="$name-$version-$arch.zip"
    mv -f "$staging/$filename" "$release_dir/$filename"
    ok "Created $release_dir/$filename"
  done
else
  build_app "$(uname -m)" "$app"
fi
count=$((count+1))
printf '%d\n' "$count" > build/count
case $action in
  --run) progress 'Open app'; open "$app";;
  --install|--install-only)
    progress "Install in $applications"
    # Copy and verify on the destination volume before publishing the bundle.
    staging=$(mktemp -d "$applications/.$name.XXXXXXXX")
    trap 'rm -rf "$staging"' EXIT
    ditto "$app" "$staging/$name.app"
    codesign --verify --strict "$staging/$name.app"
    if [[ -n $installed && ( -L $destination || $(stat -f '%d:%i' "$destination") != "$previous" ) ]]; then
      echo 'The installed app changed during the build. Rerun the installer.' >&2
      exit 1
    fi
    # Atomically swap bundles or create exclusively. On failure the old app stays put.
    xcrun swift -e '
      import Darwin
      let args = CommandLine.arguments
      let flags = args[3].isEmpty ? RENAME_EXCL : RENAME_SWAP
      if renamex_np(args[1], args[2], UInt32(flags)) != 0 {
          perror("Cannot install app")
          exit(1)
      }
    ' "$staging/$name.app" "$destination" "$installed"
    if [[ -n $installed ]]; then
      ok "Updated $destination from v$installed to v$version"
    else
      ok "Installed $destination"
    fi
    if [[ $action == --install ]]; then progress 'Open installed app'; open "$destination"; fi;;
  --selftest|--ui-test)
    progress "Run ${action#--}"
    "$app/Contents/MacOS/$name" "$action";;
esac
printf '\n'
ok "Build #$count complete in ${SECONDS}s"
printf '\n'
