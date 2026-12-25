#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name=ArfanMenu3
app="build/$name.app"
flags=(-Onone)
if [[ ${1:-} == --release ]]; then flags=(-O); shift; fi
usage() {
  echo "Usage: ./build.sh [--release] [--run | --zip | --zip-arm | --zip-x86 | --install | --install-only | --selftest]" >&2
  exit 2
}
if (( $# > 1 )); then usage; fi
action=${1:-}
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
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
identifier=$(plutil -extract CFBundleIdentifier raw Resources/Info.plist)
cli_identifier="$identifier.cli"
if [[ $action == --selftest ]]; then cli_identifier="$identifier.tests.cli"; fi

# Local self-signed identities appear in the full list, not the trusted-only (-v) list.
# Resolve exactly once so the nested executable and bundle use the same certificate.
select_signer() {
  if [[ $action == --zip* || $action == --selftest ]] && [[ -z ${SIGN_IDENTITY:-} || $SIGN_IDENTITY == - ]]; then
    signer=-
    echo "Signing ad hoc for $action (separate from local builds)."
    return
  fi
  local identities candidate matches
  identities=$(/usr/bin/security find-identity -p codesigning)
  local candidates=("ArfanMenu3 Local Signing" "t1 Local Signing")
  if [[ -n ${SIGN_IDENTITY:-} ]]; then candidates=("$SIGN_IDENTITY"); fi
  for candidate in "${candidates[@]}"; do
    matches=$(awk -F'"' -v wanted="$candidate" '
      /^[[:space:]]*[0-9]+[)] / {
        split($1, parts, " ")
        hash=parts[2]
        if ($2 == wanted || toupper(hash) == toupper(wanted)) print hash
      }' <<< "$identities")
    if [[ -z $matches ]]; then continue; fi
    if [[ ! $matches =~ ^[[:xdigit:]]{40}$ ]]; then
      echo "Ambiguous signing identity: $candidate. Set SIGN_IDENTITY to the full certificate fingerprint." >&2
      exit 1
    fi
    signer=$matches
    echo "Signing app and CLI with $candidate ($signer)"
    return
  done
  echo "Stable signing identity required. Check the login keychain or set SIGN_IDENTITY. See README.md." >&2
  exit 1
}

verify_bundle() {
  local bundle=$1
  /usr/bin/codesign --verify --deep --strict "$bundle" || return 1
  if [[ $signer != - ]]; then
    local bundle_id="$identifier"
    if [[ $action == --selftest ]]; then bundle_id="$identifier.tests"; fi
    /usr/bin/codesign --verify --strict -R "=identifier \"$bundle_id\" and certificate leaf = H\"$signer\"" "$bundle" || return 1
    /usr/bin/codesign --verify --strict -R "=identifier \"$cli_identifier\" and certificate leaf = H\"$signer\"" "$bundle/Contents/MacOS/arfanmenu" || return 1
  fi
}

case $action in
  ""|--run|--install|--install-only|--selftest|--zip|--zip-arm|--zip-x86) select_signer;;
  *) usage;;
esac
if [[ $action == --install || $action == --install-only ]]; then
  flags=(-O)
  applications=${APPLICATIONS_DIR:-/Applications}
  destination="$applications/$name.app"
  installed=''
  if [[ -e "$destination" || -L "$destination" ]]; then
    plist="$destination/Contents/Info.plist"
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
      if [[ $installed == "$version" ]] && ! verify_bundle "$destination" 2>/dev/null; then
        echo "Rebuilding v$version to repair app and CLI signatures."
      else
        label='Up to date'
        if [[ $installed != "$version" ]]; then label="Keeping installed version (project v$version)"; fi
        banner "v$installed" "$label"
        printf '  %s\n' "$destination"
        if [[ $action == --install ]]; then open "$destination"; ok 'Opened existing app'; fi
        exit 0
      fi
    fi
    previous=$(stat -f '%d:%i' "$destination")
  fi
  if [[ ! -d "$applications" || ! -w "$applications" ]]; then
    echo "Cannot install: $applications is not a writable folder." >&2
    exit 1
  fi
fi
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
  --selftest)
    total=4
    app="build/tests/$name.app"
    flags+=(-D SELFTEST);;
  "") ;;
  *) usage;;
esac
mode=Debug
if [[ ${flags[0]} == -O ]]; then mode=Release; fi
if [[ -n ${installed:-} ]]; then mode="Update v$installed → v$version"; fi
banner "v$version" "$mode"
minimum=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
sources=()
while IFS= read -r file; do
  if [[ $action == --selftest && $file == Sources/App/ArfanMenu3Main.swift ]]; then continue; fi
  sources+=("$file")
done < <(find Sources -name '*.swift' | LC_ALL=C sort)
if [[ $action == --selftest ]]; then sources+=(tests/*.swift); fi
if (( $(xcrun --sdk macosx --show-sdk-version | cut -d. -f1) >= 27 )); then flags+=(-D MACOS27_SDK); fi

build_app() {
  local arch=$1 app=$2
  local macos="$app/Contents/MacOS" resources="$app/Contents/Resources" iconset n
  mkdir -p "$macos" "$resources"
  progress "Compile Swift ($arch)"
  xcrun swiftc -target "$arch-apple-macosx$minimum" -swift-version 5 -parse-as-library \
    -framework Carbon -warnings-as-errors "${flags[@]}" -module-name "$name" "${sources[@]}" -o "$macos/$name"
  xcrun swiftc -target "$arch-apple-macosx$minimum" -swift-version 5 -parse-as-library \
    -warnings-as-errors "${flags[@]}" Sources/Control/LauncherSocket.swift Tools/arfanmenu.swift -o "$macos/arfanmenu"
  /usr/bin/codesign --force --options runtime --identifier "$cli_identifier" --sign "$signer" "$macos/arfanmenu" 2>&1 | sed '/: replacing existing signature$/d' >&2
  progress 'Bundle resources'
  cp Resources/Info.plist "$app/Contents/"
  if [[ $action == --selftest ]]; then
    # Its own identity, so macOS never mistakes the test copy for the app.
    plutil -replace CFBundleIdentifier -string io.github.imarfanc.arfanmenu3.tests "$app/Contents/Info.plist"
  fi
  rm -rf "$resources/Web" "$resources/AppPalettePresets"
  cp -R Resources/Web Resources/AppPalettePresets Resources/Feedback.yaml CHANGELOG.md "$resources/"
  sips -z 256 256 Resources/AppIcon.png --out "$resources/Web/app-icon.png" >/dev/null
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
  /usr/bin/codesign --force --options runtime --sign "$signer" "$app" 2>&1 | sed '/: replacing existing signature$/d' >&2
  verify_bundle "$app"
  # macOS caches an app's icon by the date of its folder, which updating files inside does not change.
  # Copying over an installed app keeps the old date too, so --install swaps the whole folder.
  touch "$app"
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
    verify_bundle "$extracted"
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
  ok "Packaging complete in ${SECONDS}s"
  exit 0
else
  build_app "$(uname -m)" "$app"
fi
case $action in
  --run) progress 'Open app'; open "$app";;
  --install|--install-only)
    progress "Install in $applications"
    # Copy and verify on the destination volume before publishing the bundle.
    staging=$(mktemp -d "$applications/.$name.XXXXXXXX")
    trap 'rm -rf "$staging"' EXIT
    ditto "$app" "$staging/$name.app"
    verify_bundle "$staging/$name.app"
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
  --selftest)
    progress 'Run self-test'
    UV_CACHE_DIR="$PWD/build/uv-cache" "$app/Contents/MacOS/$name"
    if command -v node >/dev/null; then
      for test in tests/*.test.cjs; do node "$test"; done
    else
      echo 'Node not found; skipped JavaScript tests.' >&2
    fi;;
esac
printf '\n  %s✓%s  Built %s in %ss\n\n' "$green" "$reset" "$app" "$SECONDS"
