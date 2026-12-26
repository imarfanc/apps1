#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name=arfanhistory1
action=${1:-}
if (( $# > 1 )) || [[ -n $action && $action != --demo && $action != --selftest ]]; then
  echo "Usage: ./build.sh [--demo | --selftest]" >&2
  exit 2
fi
bold='' cyan='' green='' reset=''
if [[ -t 1 && -z ${NO_COLOR+x} && ${TERM:-} != dumb ]]; then
  bold=$'\033[1m'; cyan=$'\033[1;36m'; green=$'\033[1;32m'; reset=$'\033[0m'
fi
step=0
total=1
if [[ $action == --demo ]]; then total=2; fi
if [[ $action == --selftest ]]; then total=3; fi
progress() { step=$((step+1)); printf '  %s[%d/%d]%s  %s\n' "$cyan" "$step" "$total" "$reset" "$1"; }
printf '\n  %s%s%s\n\n' "$bold" "$name" "$reset"

swift=(xcrun swiftc -target "$(uname -m)-apple-macosx14.5" -swift-version 6 -warnings-as-errors -O)
mkdir -p build/tests
# The sample config is built in, so the file in data/ stays the only copy to edit.
mkdir -p build/generated
{ printf 'enum Sample {\n    static let yaml = #"""\n'; cat data/config.sample.yaml; printf '\n"""#\n}\n'; } > build/generated/sample.swift
sources=(build/generated/sample.swift)
while IFS= read -r file; do sources+=("$file"); done < <(find src -name '*.swift' ! -name main.swift | LC_ALL=C sort)
progress 'Compile Swift'
compiling=()
"${swift[@]}" -module-name "$name" "${sources[@]}" src/main.swift -o "build/$name" & compiling+=($!)
if [[ $action == --selftest ]]; then
  "${swift[@]}" -parse-as-library -module-name "${name}tests" "${sources[@]}" tests/*.swift -o "build/tests/$name" & compiling+=($!)
  # Each component must build by itself, or it can't be copied to another tool.
  for file in src/components/*.swift; do "${swift[@]}" -parse-as-library -typecheck "$file" & compiling+=($!); done
fi
failed=0
for job in "${compiling[@]}"; do wait "$job" || failed=1; done
if (( failed )); then exit 1; fi
# Shells opened before the rename still run the old name.
ln -sfn "$name" build/arfanhistory

case $action in
  --demo)
    progress 'Open zsh with fake history: press Up, or type exit'
    home=$(mktemp -d "${TMPDIR:-/tmp}/arfanhistory1-demo.XXXXXXXX")
    trap 'rm -rf "$home"' EXIT
    cp demo/zshrc "$home/.zshrc"
    awk -v now="$(date +%s)" -f demo/history.awk demo/history > "$home/history"
    # A copy of your settings, if you name a file. Otherwise the picker creates the default one in the temporary home.
    settings=${ARFANHISTORY1_CONFIG:-${ARFANHISTORY_CONFIG:-}}
    if [[ -n $settings ]]; then
      mkdir -p "$home/.config/arfanhistory1"
      cp "$settings" "$home/.config/arfanhistory1/config.yaml"
    fi
    # A clean environment and home, and -d for no global startup files: nothing of the real shell is read or written.
    env -i HOME="$home" ZDOTDIR="$home" TERM="${TERM:-xterm-256color}" LANG=en_US.UTF-8 PATH=/usr/bin:/bin \
      COLORTERM="${COLORTERM:-}" NO_COLOR="${NO_COLOR:-}" \
      ARFANHISTORY1_PLUGIN="$PWD/shell/arfanhistory1.zsh" /bin/zsh -d -i || true
    exit 0;;
  --selftest)
    progress 'Run unit tests'
    "build/tests/$name"
    progress 'Run PTY tests in throwaway shells'
    /usr/bin/python3 tests/pty_test.py;;
esac
printf '\n  %s✓%s  Built build/%s in %ss\n\n' "$green" "$reset" "$name" "$SECONDS"
